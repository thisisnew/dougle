import { createHash } from 'node:crypto'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { existsSync, readdirSync, readFileSync, renameSync, mkdtempSync, mkdirSync, writeFileSync, rmSync, symlinkSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { spawnSync } from 'node:child_process'

const sample = {
  scope: '입고', intent: '확정 시점', case: 'general', question: '언제 확정하나요?',
  answer: '검수 후 확정합니다.', claims: ['S001/C01'], sources: ['S001'], reviewed: true,
}
function fixture(t) {
  const home = mkdtempSync(join(tmpdir(), 'dougle-materials-'))
  t.after(() => rmSync(home, { recursive: true, force: true }))
  const root = join(home, '.dougle')
  mkdirSync(join(root, 'sources'), { recursive: true })
  for (const key of ['S001', 'S002']) writeFileSync(join(root, 'sources', key + '.md'), 'State: read\n')
  const perl = (argv, input, previous) => spawnSync('perl', argv, {
    env: { ...process.env, HOME: home, DOUGLE_PREVIOUS: previous || '' },
    input: JSON.stringify(input), encoding: 'utf8',
  })
  const run = (args, input, previous) => perl([resolve('skills/dougle-ask/assets/materials.pl'), ...args], input, previous)
  const read = (...args) => {
    const result = run(...args)
    assert.equal(result.status, 0, result.stderr)
    return JSON.parse(result.stdout)
  }
  return {root, run, read, perl}
}

test('reuse the confirmed intent, preserve evidence, distinguish scope and event, pin selections', t => {
  const {read, run, root} = fixture(t)
  const first = read(['record'], sample)
  const [match] = read(['lookup'], '입고')
  assert.equal(match.ref, first.ref)
  assert.equal(match.answer, undefined)
  assert.deepEqual(read(['lookup'], '출고'), [])
  const update = {...sample, question: '확정 시점은?', answer: '검수 후 확정합니다. 보류 건은 제외합니다.',
    sources: ['S002'], claims: ['S002/C02']}
  assert.notEqual(run(['record'], update).status, 0)
  const current = read(['record'], update, first.ref)
  assert.equal(current.id, first.id)
  assert.deepEqual(current.claims, ['S001/C01','S002/C02'])
  assert.deepEqual(current.sources, ['S001','S002'])
  assert.deepEqual(read(['list']), [current])
  assert.notEqual(run(['select', first.ref]).status, 0)
  assert.notEqual(run(['record'], sample, first.ref).status, 0)
  const other = read(['record'], {...sample, scope: '출고'})
  const event = read(['record'], {...sample, case: '첫 번째 지연'})
  assert.equal(read(['list']).length, 3)
  assert.deepEqual(read(['select', current.ref, event.ref]), [current,event])
  assert.notEqual(run(['select']).status, 0)
  assert.notEqual(run(['select', current.ref, current.ref]).status, 0)
  writeFileSync(join(root,'sources/S002.md'), 'State: disconnected\n')
  assert.notEqual(run(['select', other.ref, current.ref]).status, 0)
  assert.equal(read(['list']).length, 2)
})

test('reject unreviewed, sensitive, malformed, orphaned and symlinked records before storage', t => {
  const {read, run, root} = fixture(t)
  symlinkSync('S001.md', join(root,'sources/S003.md'))
  for (const bad of [{reviewed:false}, {raw:'transcript'}, {claims:[]}, {claims:['S002/C02']},
    {sources:['S003'], claims:['S003/C01']}, {sources:['../S001']}, {sources:['S999'], claims:['S999/C01']},
    ...['https://example.org', 'someone@example.org', '010-1234-5678', 'token=xyz', '/Users/test/key'].map(answer => ({answer}))]) {
    const result = run(['record'], {...sample, ...bad})
    assert.notEqual(result.status, 0)
    assert.equal(result.stdout,'')
  }
  assert.deepEqual(read(['list']), [])
})

test('publication gate checks the exact question and evidence set', t => {
  const {read, perl, root} = fixture(t)
  const q = read(['record'], sample)
  const stage = join(root,'stage')
  mkdirSync(stage)
  const claim = {id:'S001/C01',scope:'S001',core:{statement:sample.answer,scope:'S001',dependencies:[]},
    dependencies:[],evidence:[{source:'S001',revision:'v1',locator:'policy',provenance:'observed'}],
    history:[],alternatives:[],status:'needs_recheck'}
  const qa = {...claim, id:q.id, core:{...claim.core, statement:sample.question+' '+sample.answer,
    dependencies:[claim.id]}, dependencies:[claim.id]}
  function check(local, refs=[q.ref]) {
    const json = claims => JSON.stringify({format:'dougle-publication/v1',project:'demo',claims,files:{}})
    const paths = ['b','l','r','f'].map(name => join(root,name))
    for (const [i,path] of paths.entries()) writeFileSync(path, json(i % 2 ? local : []))
    writeFileSync(join(stage, 'publication.md'), '# Dougle publication\n\n```json\n'+json(local)+'\n```\n')
    return perl([resolve('skills/dougle-publish/scripts/check-publication.pl'),...paths,stage,'--questions',...refs])
  }
  const good = check([claim, qa])
  assert.equal(good.status, 0, good.stderr)
  assert.match(check([claim, {...claim,id:'S001/C02'}]).stderr, /question_claim_scope/)
  assert.match(check([{...claim,evidence:[{...claim.evidence[0],source:'S002'}]}]).stderr, /question_source_scope/)
  assert.match(check([claim], []).stderr, /question_selection_required/)
  assert.match(check([claim], ['unknown']).stderr, /question_unavailable/)
})

test('approved wording is separate and expires for another destination or changed evidence', t => {
  const {root, perl} = fixture(t)
  mkdirSync(join(root, 'sharing'))
  const cmd = resolve('skills/dougle-publish/scripts/share-copy.pl')
  const target = {repository:'demo/team', branch:'main', package:'knowledge/demo', id:'S001/C01', inputs:['sources/S001.md']}
  function use(op, options={}) {
    return perl([cmd,op], {...target, ...options})
  }
  const before = JSON.parse(use('lookup').stdout)
  assert.ok(before.fingerprint && !before.proposed)
  const approval = {...before, proposed:'입고 담당자가 확인합니다.', approved:true}
  assert.notEqual(use('approve', {...approval, proposed:'person@example.com'}).status, 0)
  assert.notEqual(use('approve', {...approval, approved:false}).status, 0)
  const saved = use('approve', approval)
  assert.equal(saved.status, 0, saved.stderr)
  assert.equal(JSON.parse(use('lookup').stdout).proposed, approval.proposed)
  for (const change of [{repository:'demo/other'}, {branch:'dev'}, {package:'knowledge/other'}, {id:'S001/C02'}]) {
    assert.equal(JSON.parse(use('lookup',change).stdout).proposed, undefined)
  }
  assert.notEqual(use('lookup',{inputs:['../policy']}).status, 0)
  writeFileSync(join(root, 'sources/S001.md'), 'State: changed\n')
  assert.equal(JSON.parse(use('lookup').stdout).proposed, undefined)
  assert.notEqual(use('approve',approval).status, 0)
})

test('correction preview follows downstream evidence, handles cycles and rejects stale or hypothetical approvals', () => {
  const run = (input, ref) => spawnSync('perl', [resolve('skills/dougle-ask/assets/impact.pl'), ...(ref ? ['check',ref] : [])],
    {input: JSON.stringify(input), encoding:'utf8'})
  const nodes = ['order','stock','cancel','retry','unrelated'].map(id =>
    ({id, revision:'v1', status:'verified', change:'재고 차감 정책 수정'}))
  const edge = (from, to, status='verified') => ({from,to,status,basis:'rule-1'})
  const plan = {mode:'correction', nodes, roots:['order'], edges:[
    edge('order','stock'),edge('stock','cancel'),edge('cancel','stock'),edge('order','retry','possible'),
    edge('unrelated','order'),
  ]}
  const preview = run(plan)
  assert.equal(preview.status,0,preview.stderr)
  const {items,eligible,ref} = JSON.parse(preview.stdout)
  assert.deepEqual(eligible,['order','stock','cancel'])
  assert.deepEqual(items.map(i=>i.depth), [0,1,1,2])
  assert.equal(items.find(i=>i.id==='retry').checked,false)
  assert.equal(items.at(-1).verifiedVia,'stock')
  assert.equal(run(plan,ref).status,0)
  for (const field of ['change','revision']) {
    const next=structuredClone(plan)
    next.nodes[1][field]+=' updated'
    assert.notEqual(run(next,ref).status,0)
  }
  const analysis = {...plan, mode:'impact', nodes:nodes.map(({change,...n})=>n)}
  const result=JSON.parse(run(analysis).stdout)
  assert.deepEqual(result.eligible,[])
  assert.notEqual(run(analysis,result.ref).status,0)
  assert.notEqual(run({...plan,edges:[edge('order','missing')]}).status,0)
  assert.notEqual(run({...plan,nodes:[...nodes,nodes[0]]}).status,0)
})

function deletion(t) {
  const f = fixture(t)
  const invoke = (args, data) => f.perl([resolve('skills/dougle-remove/assets/erase.pl'), ...args], data)
  function erase(args, data) {
    const result = invoke(args, data)
    assert.equal(result.status, 0, result.stderr)
    return JSON.parse(result.stdout)
  }
  return {...f, invoke, erase}
}

function oldBackup(root, name, targets) {
  const dir=join(root,'recovery',name)
  mkdirSync(join(dir,'before','sources'),{recursive:true})
  const path='sources/'+targets[0]+'.md'
  writeFileSync(join(dir,'before',path),'old')
  writeFileSync(join(dir,'record.json'),JSON.stringify({format:'dougle-recovery/v1',kind:'source',
    state:'ready', targets, files:{[path]:createHash('sha256').update('old').digest('hex')}}))
  return dir
}

test('permanent deletion removes selected local records, details, summaries, copies and rollback files only', t => {
  const {root,read,erase} = deletion(t)
  const q=read(['record'],sample)
  const unit=join(root,'materials/S001')
  mkdirSync(unit,{recursive:true})
  writeFileSync(join(unit,'U000001.md'),'detail')
  const cache=join(root,'sharing/approved-copies')
  mkdirSync(cache,{recursive:true})
  const copy=['demo/team','main','knowledge/shop','S001/C01']
  const file=join(cache,createHash('sha256').update(JSON.stringify(copy)).digest('hex')+'.json')
  writeFileSync(file,'private copy')
  const old=oldBackup(root,'old',['S001'])
  const other=oldBackup(root,'other',['S002'])
  const selection={sources:['S001'],copies:[copy]}
  const plan=erase(['plan'],selection)
  assert.equal(plan.legacy,1)
  const source=join(root,'sources/S001.md')
  assert.ok(existsSync(source))
  assert.equal(erase(['stage',plan.ref],selection).state,'pending')
  const pending=join(root,'.deleting',plan.ref)
  assert.equal(readFileSync(join(pending,'before/sources/S001.md'),'utf8'),'State: read\n')
  writeFileSync(join(pending,'work','임시.md'),'temporary')
  assert.equal(erase(['finish',plan.ref],{}).state,'deleted')
  for (const path of [old,source,file,unit,join(root,q.id+'.json'),pending]) assert.equal(existsSync(path),false,path)
  assert.deepEqual(readdirSync(join(root,'.deleting')),[])
  assert.ok(existsSync(join(root,'sources/S002.md')))
  assert.ok(existsSync(join(other,'record.json')))
})

test('mixed legacy backups, stale input and links fail before a destructive move', t => {
  const {root,invoke,erase}=deletion(t)
  const source=join(root,'sources/S001.md')
  const selection={sources:['S001']}
  const {ref}=erase(['plan'],selection)
  writeFileSync(source,'edited')
  assert.match(invoke(['stage',ref],selection).stderr,/stale_plan/)
  assert.notEqual(invoke(['plan'],{sources:['../S001']}).status,0)
  oldBackup(root,'mixed',['S001','S002'])
  assert.match(invoke(['plan'],selection).stderr,/mixed_backup/)
  symlinkSync(join(root,'sources'),join(root,'materials'))
  assert.match(invoke(['plan'],selection).stderr,/link/)
  assert.equal(readFileSync(source,'utf8'),'edited')
})

test('fetch only drops the imported copy and rejects changed or reintroduced records', t => {
  const {root,invoke,erase}=deletion(t)
  const source=join(root,'sources/S001.md')
  const selection={fetch:'demo/team@abcdef0 knowledge/demo/', sources:['S001']}
  assert.match(invoke(['plan'],selection).stderr,/private_source/)
  writeFileSync(source,'Imported-From: otherdemo/team@abcdef0 knowledge/demo/sources/S001.md\n')
  assert.match(invoke(['plan'],selection).stderr,/private_source/)
  writeFileSync(source,'Imported-From: demo/team@abcdef0 knowledge/demo/sources/S001.md\n')
  const {ref}=erase(['plan'],selection)
  erase(['stage',ref],selection)
  writeFileSync(source,'independent correction')
  assert.match(invoke(['finish',ref],{}).stderr,/not_removed|private_source/)
  assert.equal(readFileSync(source,'utf8'),'independent correction')
  assert.ok(existsSync(join(root,'.deleting',ref,'before/sources/S001.md')))
})

test('fetch deletes an exact import and its legacy fetch snapshot, preserving independent records', t => {
  const {root,invoke,erase}=deletion(t)
  const source=join(root,'sources/S001.md')
  writeFileSync(source,'Imported-From: github.com/demo/team@abcdef0 knowledge/demo/sources/S001.md\n')
  const old=oldBackup(root,'fetch',['S001'])
  const record=join(old,'record.json')
  const meta=JSON.parse(readFileSync(record))
  writeFileSync(record,JSON.stringify({...meta,kind:'fetch'}))
  const selection={fetch:'demo/team@abcdef0 knowledge/demo/',sources:['S001']}
  const {ref}=erase(['plan'],selection)
  erase(['stage',ref],selection)
  assert.match(invoke(['plan'],{sources:['S002']}).stderr,/pending/)
  erase(['finish',ref])
  assert.ok(!existsSync(source) && !existsSync(old))
  assert.ok(existsSync(join(root,'sources/S002.md')))
})

test('disconnect requires the exact binding to be moved before final cleanup', t => {
  const {root,erase,invoke}=deletion(t)
  const binding=join(root,'sharing','team')
  mkdirSync(binding,{recursive:true})
  writeFileSync(join(binding,'binding.md'),'team')
  const selection={packages:['team']}
  const {ref}=erase(['plan'],selection)
  erase(['stage',ref],selection)
  assert.match(invoke(['finish',ref]).stderr,/binding_remains/)
  const work=join(root,'.deleting',ref,'work','sharing')
  mkdirSync(work)
  renameSync(binding,join(work,'team'))
  erase(['finish',ref])
  assert.ok(!existsSync(binding) && !existsSync(work))
})

test('cleanup after a commit interruption never replays deletion on the active store', t => {
  const {root,erase,invoke}=deletion(t)
  const selection={sources:['S001']}
  const {ref}=erase(['plan'],selection)
  erase(['stage',ref],selection)
  const pending=join(root,'.deleting')
  const committed=join(pending,'committed-'+ref)
  renameSync(join(pending,ref),committed)
  const active=join(root,'sources/S001.md')
  writeFileSync(active,'new independent content')
  const link=join(committed,'work','foreign')
  symlinkSync(active,link)
  assert.match(invoke(['finish',ref]).stderr,/link/)
  rmSync(link)
  assert.equal(erase(['finish',ref]).state,'deleted')
  assert.deepEqual(readdirSync(pending),[])
  assert.equal(readFileSync(active,'utf8'),'new independent content')
})

test('qualified legacy IDs do not remove the same source ID in another workspace', t => {
  const {root,erase}=deletion(t)
  const legacy=join(root,'workspaces/old/sources')
  mkdirSync(legacy,{recursive:true})
  writeFileSync(join(legacy,'S001.md'),'legacy')
  const selection={sources:['old~S001']}
  const {ref}=erase(['plan'],selection)
  erase(['stage',ref],selection)
  erase(['finish',ref])
  assert.ok(!existsSync(join(legacy,'S001.md')))
  assert.ok(existsSync(join(root,'sources/S001.md')))
})
