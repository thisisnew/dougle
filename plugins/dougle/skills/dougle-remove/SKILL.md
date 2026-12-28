---
name: dougle-remove
description: Permanently delete selected connected sources or disconnect a fetched team knowledge package from the local Dougle store on explicit request. Keep independent evidence, business originals and remote repositories intact. Record previously shared deletions for later publish confirmation. No local undo.
---

# Dougle remove

작업 시작 시 [동반 스킬 점검과 외부 도구 연결](../dougle-ask/references/companions.md)을 따릅니다. 문체 스킬 실패와 무관하게 진행하고, 외부 도구는 필요한 시점에만 설치·연결 동의를 받습니다.

Always use respectful Korean 존댓말 in explanations, confirmations, follow-ups and errors. Do not mirror casual user wording; review every authored sentence before sending. Preserve clearly marked original quotes and code.

Use the current AI session and its existing tools. Do not install a runtime, start a server, run a Dougle executable or launch another AI. Read [the organization protocol](references/organization.md) and [record rules](references/records.md) before any change. For a fetched package, or when any sharing binding exists (removal notes), also read [the sharing protocol](references/sharing.md); for a fetched package also read [ordered merge decisions](references/merge.md). Only Dougle's local memory files under the common user store may be written. Company code, documents, DBs and other business originals are never modified or deleted, and remote repositories are never written; removing an imported package does not unpublish it for anyone else. Previously shared items leave a team package only when the user later selects them in a publish comparison and confirms.

Use the shared [host integration contract](../dougle-ask/references/host-integration.md) for tool mapping. A memory write must be supported and authorized by the host; if not, report the removal as incomplete.

## Resolve exactly what to remove

For a restore or recent-deletions request, explain that completed deletions have no local undo. Stop without deleting or reconnecting anything.

Act only on an explicit removal request. Resolve each target to an exact record: a source by its record ID (qualified legacy IDs such as `old~S001` stay qualified), a fetched package by its sharing binding (repository identity, branch, package path and project ID). Copy IDs exactly from the request or the store; never match by a similar title, folder basename or display name. If a target is missing or ambiguous, ask once with concrete options instead of guessing. Report targets that were not found; never widen the scope to related sources, other packages or the whole store.

For a removal request the action is delete (지우기). For a fetched package it is also called 연결 끊기 (disconnect): deleting a package removes what came with it and ends the connection.

| Target | Delete |
|---|---|
| Connected source | Remove the Dougle source record and the claims supported only by it. Keep claims that other sources or the user's own statements also support, without the removed evidence. |
| Fetched team package | Remove every topic imported from that package as a whole, including claims and corrections the user added to those topics, and the package's imported source records, then delete the package's binding folder (`sharing/<binding-id>`). Topics the user created outside the package stay; their claims lose only the package's evidence. The team repository is not affected and the next publish offers nothing from this package for deletion. |

A binding left marked removed by an earlier version (no imported knowledge, `State: removed`) is deleted the same way when the user asks to disconnect or clean it up.

Requests such as "지워 줘", "더 이상 쓰지 않음" or "정리해 줘" for a named target mean delete; "연결 끊기" for a package means the same delete. Deletion is permanent. A request originating from the Dougle GUI cleanup screen names the targets and was already confirmed by the user; proceed without asking again unless a target no longer resolves or the store changed in a way that alters what would be removed. A source record already marked `disconnected` by an older version is a normal delete target.

## Plan before writing

[영구 삭제 절차](references/deletion.md)를 먼저 읽습니다. 상세 단위, 관련 질문 요약, 승인된 공유용 사본과 해당 자료의 과거 복구본을 포함해 삭제 범위를 확인합니다. CLI에서는 삭제 후 되돌릴 수 없다는 점과 영향을 안내하고 확인을 받습니다.

Before any edit, read the affected records completely and build a plan:

1. For each selected source, list the topics and claims that cite it (evidence lines, source links, topic source lists and the source record's related topics). Split them into claims supported only by the selected targets and claims that also cite another source, a local observation or a reported user statement.
2. For each selected package, use its binding, the import ID mapping and the import markers (`Imported-From`, imported revision, original remote IDs) to list the imported sources and the topics imported from it. Every one of those topics is removed whole, with any claims, evidence and corrections the user added to it. Then list the topics outside the package whose claims cite the package's sources or link to its topics; those follow the source rule below.
3. List incoming links from remaining notes to anything planned for removal, and index pointers to update.
4. Check the user's own publish bindings under `sharing/` (excluding the binding of a package being removed). For each binding, list the planned-for-removal claims and sources that are present in its common base or last pinned remote projection (publication.md). These were previously shared and need a removal note.

Outside the topics of a removed package, a claim with any surviving support is never deleted. Remove only the evidence references and lineage that belonged to the removed target, keep the claim, and mark it `needs_recheck` when the removed evidence was part of what established it. If the remaining support is too weak to stand alone, keep the claim and say so in the report; do not silently promote it or delete it.

## Local additions inside a package's topics

Claims, evidence and corrections the user added to a topic imported from the package are deleted with that topic; they cannot be recovered locally. Do not move them into a new local topic or rename the topic to keep them. Count them in the preview and report as removed local additions.

## Leave removal notes for the next publish

Removing knowledge locally does not change any team repository. So that the next regular publish can compare previously shared items for deletion, write the removal notes before deleting any claim body: append one entry per previously published claim or source to `sharing/<binding-id>/removals.md` in the format the [sharing protocol](references/sharing.md) defines (ID as published, kind, last published commit, action, short neutral reason, time, operation ID, state `pending`). Use portable IDs and a neutral reason only, such as `source deleted by the publisher`; never personal paths or note contents. The notes live outside topic notes, so they survive the deletion. Deleting a package writes no notes for that package's own binding, which is deleted; its imported claims that the user had published to another of their own bindings get notes for that other binding. Deleting an imported source while its package stays writes notes for that package's binding. Notes delete nothing remotely by themselves: the next publish lists eligible pending items preselected. Only the items the user keeps selected and confirms leave the package.

## Apply permanent deletion

Use [the deletion procedure](references/deletion.md) and the installed `erase.pl` for plan, stage and finish. Keep the store under a single writer throughout the changes. Before stage, recheck the confirmed scope and prepare removal notes. After stage, save temporary originals of shared files only inside this operation's work directory before writing the notes or editing shared files.

Patch only affected sections. Preserve unrelated claims, provenance, corrections, times and conflicts. Remove obsolete evidence, history, links, maps and index entries. For a package remove the exact binding last. Check remaining links and pending publish IDs. Never rebuild deleted content from indexes. Report completion only after finish confirms cleanup.

## Report

Report the counts of removed topics, claims and local additions, retained claims, items marked `needs_recheck` and any unfinished work. Say that completed deletions cannot be undone locally. Disconnecting a package leaves the team repository intact. A later fetch starts a new connection. When removal notes were written, tell the user for each binding "다음에 <package>에 게시할 때 지운 항목 N개를 비교합니다. 팀원이 고친 항목은 보류하고 나머지는 기본 선택합니다. 팀에 남길 항목은 게시 전에 선택을 해제하세요." Nothing was removed remotely yet.

## Load task details before acting

Read the [organization core](references/organization.md) and follow its conditional reference triggers. Before source or topic memory writes read [record rules](references/records.md); before verification or verification-record updates read [freshness rules](references/freshness.md). For a fetched package also read [operation scope](references/operations.md). Do not load unrelated detail files or reread unchanged instructions still in active context. Never omit needed evidence or scope checks to reduce context.
