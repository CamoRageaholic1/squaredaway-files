# Security and durability review (SquaredAway Files, internal name Arbor)

Reviewer: Mythos. **Pass 2**, 2026-11-28. Written 00:58 local against engine `9e290eb`; SEC-044 found 01:07 at
`d5bac42` and its fix retested 01:30; the three Lows found in this pass retested 01:50; this verdict rewritten 01:58
against engine `086c402` (tests `7d008cf`). Pass 1 (00:02) was written before the engine could run; this pass has
run it. **Phase D addendum, 03:55 local, updated 06:10** (renamed tree): the soak's memory measure was wrong and is
replaced, one Low finding was new (SEC-049, fixed in `ebf62ef`, retested, then reviewed adversarially), the app now
has one reviewed system-open call, and the release gate (`scripts/check.sh`) went fully green for the first time at
`7c48584` (Fable, 04:38: 21 of 21 checks) and again at `372c851` (07:02, covering every engine and app commit up
to `b216644`). That gate is not permission to distribute.
Requirements: `docs/SECURITY_REQUIREMENTS.md` (SR-*). Threat model: `docs/THREAT_MODEL.md`. Tests:
`Tests/SquaredAwaySecurityTests/` (run with `./scripts/test.sh Tests/SquaredAwaySecurityTests`, inside the write jail).

**Would I ship today? Not yet, to anyone but the owner.** **2026-12-15 14:46: THE OWNER HAS ANSWERED
(`docs/OWNER_DECISIONS.md`, "Owner answers (2026-12-15)").** SEC-042, SEC-043 and the leftover copy folder limit
(part of SEC-054) are accepted for v1 in writing (answers 1 to 3). Both builds ship (answer 5, which overrules my
sandbox-only advice): the non-sandboxed build's weakness is recorded below as SEC-059, ACCEPTED, Low. Reading the
code for it again I found SEC-060 (Info, by reading, no test): the folder list and the saved rules are read at
launch without the owner and permission checks the journal makes (SR-D1). A hardening proposal for both is in
SEC-059 and goes to the chief; NOTHING IS BUILT, and v1 stays frozen at `release-gate-green-7`, whose
`RootAccess.swift`, `RuleSetStore.swift`, `AppModel.swift` and `bundle.sh` are the files I read (no difference
from the tag). Nothing of mine on v1 is open above Low. What still stops "anyone else": the owner's trial and
sign-off, and the sandboxed build, which ships now and which no person has launched yet (one scripted run by
the app lead, read by me, not run). My answer: yes for the owner's own trial with a backup, on the internal
disk; not yet for anyone else.** **2026-11-29 13:27: THE TWELFTH FULL CHECK IS GREEN
(reported by the data-integrity lead at 13:26; one run, 12:51 to 13:25, on `898d841`, whose code is that of
`6c47b22`): every step passed, core 157, safety 194, security 162 in 31 suites (MY suite, unchanged, run inside
this check, not by me), app model 30, soak flat, no known issue in any suite.** Against the trial build's tag it
is fifteen files, all on the app side: the owner's first trial finding (P11), the thirteen first-run fixes with
the destination chooser, the sentences I asked to be made true, the icon, and the fix for the chooser storing
text the engine reads as another place (AS-058, which is my U3-1). I READ EVERY ONE OF THOSE COMMITS from this
seat for one thing, that none opens a new way to a file, and none does; the chooser is a system panel that
offers folders only, has no New Folder button, keeps nothing but text, and whatever it writes the engine checks
again at preview and at Apply. The ENGINE is the one of `52dc132` with fifteen lines of wording (`ae60574`); my
three sanitizer builds were on `52dc132` and I have not run them on anything since. NOT SHOWN BY THIS CHECK OR
BY ME: the new screens as drawn (the chooser panel, the new menu, the icon), a sanitizer run on the app
commits, the second vendor's read of the first-run batch, and everything in the list further down that needs
a real disk, a real stick or a real iCloud folder. One smaller point of mine on the chooser's hint line is
still open (a typed or imported destination that begins with a slash followed by a combining mark gets the
line "For this folder, goes to"; the preview shows the truth). Waiting on the owner as before: his written
acceptance of SEC-042, SEC-043 and the leftover limit, and his sign-off. My answer is unchanged: yes for the
owner's own trial with a backup, on the internal disk; not yet for anyone else.** **2026-11-29 10:00: THE SECOND VENDOR HAS READ
`52dc132` AND CLOSED THE CLASS (her line on the board at 09:59).** She read the diff from `95e9f3d` to `52dc132`
against her own C2 and traced all six users of the look: C2 / AS-057 is fixed and no caller goes around it. She
ran nothing; the runs are the data-integrity lead's and mine (three builds at 05:30). That was the one item
"not covered by anything" that another reader could close; it is closed. **The owner has been trying the trial
build since about 09:40.** His first finding (an empty rule set picker) was fixed in the app only (`7a07943`):
I read it (wording and one control, two functions the app already had, no new way to a file) and the engine is
unchanged since the trial build (the diff over `Sources/SquaredAwayCore` from `ae60574` is empty), so my three
builds on engine `52dc132` still speak for it. I did NOT run my suite on `7a07943`, and nobody has seen the new
menu on a screen. More app-only wording fixes are being made while he tries it; the twelfth full check waits
until he is done with the Mac. Still not covered by anything: a real failing disk, a real stick, a real iCloud
placeholder, power loss, the rendered windows, the real privacy prompts, clones, network disks. Still waiting on
the owner: written acceptance of SEC-042, SEC-043 and the leftover limit. My answer is unchanged: yes for the
owner's own trial with a backup, on the internal disk; not yet for anyone else.** **2026-11-29 07:05: the eleventh full check is green
(reported by the data-integrity lead at 07:02) on the tree that is `52dc132` plus the two wording commits: every
step passed, core 157, safety 194, security 162 (my suite, unchanged), app model 17, soak flat, no known issue in
any suite. This is the build meant for the owner's trial; the tag is the chief's to set. What I can say of it
from my seat: the engine that decides and acts is the one I ran in three builds at 05:30 (`52dc132`); on top of
it are sentences only, which I read and did not run under the sanitizers; my suite ran on it once, inside this
check. One cosmetic point is unanswered and not mine (the app's new "add the folder back" hint may show on a row
whose path happens to hold those words). Everything listed below as not covered still is. My answer: yes for
the owner's own trial with a backup, on the internal disk; not yet for anyone else.** **2026-11-29 06:25: the
tenth full check is green on
the tree at `52dc132` (reported by the data-integrity lead at 06:03: every step passed, core 157, safety 194,
security 162, app model 17, soak flat at 1580 s, no known issue in any suite), and the chief tagged
`release-gate-green-5` on it at 06:06. C2 is verified fixed the full way: the new cases fail on the old code (the
data-integrity lead's run, 26 issues, all in the two swapped-folder cases) and pass on the fix. No finding of
mine is open; none is open in the safety audit. SINCE THE TAG the engine has changed again, WORDS ONLY
(`ae60574`: 15 lines of sentences in four engine files, plus one app view): I read the diff and it changes no
logic, only what the app says; I have not run my suite on it and was not routed to; the eleventh full check, which
tags the trial build, will run it. Not covered by anything, unchanged: the second vendor's read of `52dc132`
(after 09:57), a real failing disk, a real stick, a real iCloud placeholder, power loss, the rendered windows,
the real privacy prompts, clones, network disks. Waiting on the owner: written acceptance of SEC-042, SEC-043
and the leftover limit. My answer: yes for the owner's own trial with a backup, on the internal disk; not yet
for anyone else. The gate's own last line stands: not permission to distribute.** **2026-11-29 05:30: on the
engine lead's `52dc132`
(the fix for C2, the audit's AS-057) my suite passes in all three builds: 162 tests in 31 suites, plain,
ThreadSanitizer and AddressSanitizer, no reports, no known issue, every fence at 0 unreviewed and unchanged
(jailed, one at a time, on the committed tree `d33a839`). The change is one check inside the look, shared by both
definite answers: "nothing there" and "something there" now each count only when the recorded folder, opened
again, is still the one the answer came from; otherwise the answer is "unknown" and the step stays open, naming
the copy. No caller changed. I read it; this time I checked it against the first reader's table of what each
answer means to each of the five callers, which is the step I skipped at 00:30. The behaviour is shown by the
engine lead's core tests (13 new cases that fail on the old code, by his run) and the data-integrity lead's two
suites (157 and 194, green); the first reader closed the class by source read. In two of my three runs the two
test disks got the same volume number. STILL OUTSTANDING: the tenth full check (next), the second vendor's read
of `52dc132` (after 09:57; by the owner's rule the tag does not wait for it, and she has found something on every
read so far, C2 included), the owner's written acceptance of SEC-042, SEC-043 and the leftover limit. No finding
of mine is open. My answer is unchanged: yes for the owner's own trial with a backup, on the internal disk; not
yet for anyone else.** **2026-11-29 05:05: THE SECOND VENDOR READ `95e9f3d`
(04:59) AND AGAIN FOUND ONE THING: C2, Low, a source finding, not yet shown by a test. The fix for C1 holds by her
read (an unreadable copy, or one whose disk gives no identity, is no longer taken as gone). What is left is the
other answer of the same look: when the look FINDS something at the copy's name and it is a different item, undo
and recovery take the copy as gone; but only the "nothing there" answer is checked against the recorded path
afterwards, the "something else there" answer is not. So if the copy's folder is swapped for another in the
instant between opening it and asking for the name, a different item in the old folder reads as "the copy is
gone", and the step can end as undone while the real copy sits at its recorded place in the new folder. Nothing
is moved or lost by it; the history would say undone with a copy left behind. It needs a folder swapped inside
one look, on the copy's own disk. The engine tagged `release-gate-green-4` therefore has one Low open by source
read; the chief routes it. I READ THAT FUNCTION AT 00:30 AND DID NOT SEE THIS (see "Mistakes of mine"). My answer
is unchanged: yes for the owner's own trial with a backup, on the internal disk; not yet for anyone else.**
**2026-11-29 01:20: the ninth full check is green on
`fa2dd0a` (engine `95e9f3d`; reported by the data-integrity lead at 01:18): every step passed, core 153, safety
193, security 162 (my suite as it stands, with the fences for this engine), app model 17, the soak flat and no
slower than before the volume change (1633 s; the eighth check's 1877 s did not repeat). No known issue in any
suite; no finding is open in the safety audit and none of mine is open (SEC-042 and SEC-043 are residuals that
wait for the owner). What that green does not cover is unchanged and listed in its line: the
second vendor has not read `95e9f3d` (after 04:55); no check shows a real failing disk, a real stick, a real
iCloud placeholder, power loss, the rendered windows or the real privacy prompts; clones and network disks are
out. The limit accepted for version 1 (an empty hidden copy folder after a kill at one instant) stands. Waiting on
the owner: written acceptance of SEC-042, SEC-043 and that limit. My answer: yes for the owner's own trial with
a backup, on the internal disk or an APFS or Mac OS Extended external disk; not yet for anyone else. The gate's
own last line stands: not permission to distribute.** **2026-11-29 00:50: on the engine lead's `95e9f3d`
(the fix for the second vendor's C1, the audit's AS-055) my suite passes in all three builds: 162 tests in 31
suites, plain, ThreadSanitizer and AddressSanitizer, no reports, no known issue (jailed, one at a time, on my test
commit `7f7013c`). What changed in the engine: before undo or recovery takes the copy of a move to another disk as
gone, one look must get "no such file" for it through a folder held open on the copy's own disk, with the
recorded path still leading there; anything it cannot read or prove is "unknown", and unknown never ends as
"undone": the step stays to be undone and names the copy and the true reason. I read the change from the security
seat: it adds no place where anything is changed, opens folders only and never the item, and follows no link. It
adds one test hook, which unlike the four older ones answers in the kernel's place; my fence holds that it is
declared once, called once and never set by the app's own code, and now tests itself against a line that sets
it. The one new direct comparison of volume numbers is a listed line with its reason. The behaviour itself is
shown by the data-integrity lead's 15 cases (all pass without the wrapper, 00:36) and the engine lead's core
tests, not by me; the first reader closed the class at this commit by source read (00:30); the app check is green
(00:34). In all three of my runs on this engine the two test disks got the same volume number, so the swapped-disk
case counted each time. STILL OUTSTANDING: the ninth full check (next), the second vendor's read of `95e9f3d`
(after 04:55; by the owner's rule the tag does not wait for it, but she has found something on every read so far),
and the owner's written acceptance of SEC-042, SEC-043 and the leftover limit. No finding of mine is open. My
answer is unchanged: yes for the owner's own trial with a backup, on the internal disk or an APFS or Mac OS
Extended external disk; not yet for anyone else.** **2026-11-29 00:10: the verdict of 20:50 below stands;
one limit is now accepted for version 1 by the chief (23:50, option (b)) and my suite is brought in line with it.
The engine is unchanged and frozen at `85fd7ee`. THE LIMIT (Low, part of SEC-054): if the app dies in the instant
after it made its hidden copy folder on the other disk, or the empty copy file inside it, and before that reached
the journal, the folder stays there for good: empty, hidden, named in the step's message, the original untouched,
nothing lost. Until now my test of a killed FILE copy allowed no hidden leftover at all, so it could have turned a
full check red on behaviour the engine documents; it now allows exactly that one leftover and nothing else, and a
new test without any timing shows that what the engine really leaves at both stops passes the rule and that seven
near-misses (one copied byte, one more item, another name, no naming in the message, and so on) do not. Runs on
my test commit `c011bcd`, jailed, one at a time: plain, ThreadSanitizer and AddressSanitizer each 162 tests in 31
suites pass, no reports, no known issue. The instant itself was not hit by any random kill of mine on this engine
(0 of 162 killed file copies, 0 of 28 killed folder copies, idle machine); the engine lead saw it once under load,
cause not proven. In these three runs the two test disks got the same volume number once (the AddressSanitizer
run), so the collision evidence for SEC-057 is still the four runs of 20:10 plus that one. This is not a full
check: the ninth has not been run, the tag `release-gate-green-3` is on `d530e45`, whose tests are the older ones.
THE SECOND VENDOR'S READ OF `85fd7ee` ARRIVED AT 23:59, and again it found something: the wrong-disk class is
closed by that read (no remaining path that changes a file on the wrong disk), but ONE item is open, C1, Low, a
source finding confirmed by the first reader at 00:02 and REPRODUCED BY TEST at 00:19 by the data-integrity lead
(the audit's AS-055; `UnreadableCopyTests` in the safety suite, six of nine hidden-copy cases on `85fd7ee`, the
copy still there afterwards in all nine, the original untouched in all): a copy that is still on its
disk but cannot be READ (for example its folder lost search permission) is taken to be gone, so undo, and the
next launch after an interrupted undo, can record a step as undone while the copy is still there, unnamed.
Nothing is moved or lost by it; the history says something that is not true. The chief ruled at 00:01 that it is
fixed for version 1 (plan agreed 00:07, the engine lead is coding; then guards, my retest, both readers, a ninth
full check and a new tag). It is not mine and I have not reproduced it; the guard is the data-integrity lead's.
So `85fd7ee` is NOT the final engine, and "no finding open" is true of my file only. Waiting on the owner,
unchanged: written acceptance of SEC-042, SEC-043 and now of the leftover limit (`docs/OWNER_DECISIONS.md`).**
**20:50: the eighth full check is green on `d530e45`
(engine `85fd7ee`; reported by the data-integrity lead at 20:45), with my suite as it stands in it, 161 tests, no
known issue in any suite. No finding of mine is open. For the owner's own trial: yes, with a backup of the
folders he adds, on the internal disk and, as far as my tests reach, on an external disk formatted APFS or Mac
OS Extended (taken away and brought back, or another disk in its place, both behave; exFAT, FAT and network
disks are refused whole). For anyone else, not yet: the second vendor has not read `85fd7ee` (after 23:53) and
has found something on every read today; the first reader's read of `85fd7ee` is not on the board yet;
SEC-042 and SEC-043 await the owner's written acceptance; and no check shows a real stick, a real iCloud
placeholder, power loss, the rendered windows or the real privacy prompts. Two things from that check to keep
in view, neither a finding: the soak ran about 12 percent longer than on the tagged engine (one run each; the
first cycle much slower, cause unknown; the gate has no speed limit), and the leftover copy folder the engine
lead saw once has still not shown in any run of mine. The gate's own last line stands: not permission to
distribute.** **20:10: on Opus's `85fd7ee` (the owner's four: AS-051,
AS-052 which is my SEC-057, AS-053, AS-054 which covers my SEC-058) my suite passes in all three builds: 161
tests, plain, ThreadSanitizer, AddressSanitizer, no reports. Both findings of mine are fixed and retested (see
the table); no finding of mine is open. An item is now known by its volume's UUID and its inode, never by the
mount number, and the volume is asked at the change itself. So the limit of 18:45 on external disks is lifted
as far as my tests reach: a disk taken away and brought back, and another disk put in its place, both behave.
What keeps "not yet" for anyone else: no full check has run on `85fd7ee` (the eighth is next); the second vendor
has agreed the plan but has not read the commit (out until 23:53), and has found something on every read today;
SEC-042 and SEC-043 still await the owner's written acceptance; not shown by any check: a real USB stick, a real
iCloud placeholder, power loss, the rendered windows, the real privacy prompts. Named limits of the fix: an
exact clone of a disk cannot be told from the disk; exFAT, FAT and network disks, and any volume that reports
no UUID, are refused whole. One thing I am watching, seen by the engine lead once and not by me (0 of 16 kills
in my four runs): a killed folder copy that left its copy folder behind in a loaded run.** What follows is the
text of 19:00 and earlier, kept as the record of the tagged `2b5b775`.
**19:00: the
second vendor has read `fa75120` to `2b5b775` (18:56): CLASS NOT CLOSED at the tagged commit. Closed by that
read: AC8 as narrowed, the blocking open, X1, X2, X5. Open: the two mount-identity findings (AS-051; AS-052,
which is my SEC-057); a link copy that carries an EXTRA user attribute is still taken as equal (the rest of
AC9, a source finding); and the rule "refuse every step on a volume that cannot be checked" is not kept by
undo of a tag, by recovery's cleanup and by undo's cleanups, which never ask the volume (a source finding).
That last one corrects me: "refuses every change on exFAT, FAT and network disks", as I wrote below and told
the owner, is true of previews, applies and undo of moves, and NOT of those paths. See Mistakes. Nothing in
this changes the trial advice: internal disk only.**
**18:45: I
have an open Medium of my own on the tagged engine, SEC-057: with a DIFFERENT disk in the place of the one a
file was moved to, and its folder added again, undo can send that disk's own same-named file to its Trash and
report a clean undo (proved by test; the file is not destroyed). Together with AS-051 below this means external
disks are not ready: for the trial, add folders on the internal disk only. Neither finding blocks the gate by
its rule (Medium); both say the tagged commit should not be handed to anyone who moves files onto sticks.**
**18:10, one change to the 18:00 text below: the
data-integrity lead found AS-051 (Medium by her ranking, open, not mine) at 18:03 on the tagged commit. After an
external disk is unplugged and plugged in again under a new volume number, undoing a move ONTO that disk puts the
original back, leaves the copy on the disk, and reports a clean undo. Nothing is lost; the record is wrong. So
for the owner's trial: the internal disk as said below; with an external disk, do not unplug it between a move
and its undo, and if you did, look on the disk. My suite has no test that takes a volume away and brings it
back; that gap was in the audit's list all day and not in mine. The other direction of the same weakness (a
different disk coming up under a journaled volume number) is untested by anyone; see the threat model.**
**18:00: the seventh full check is green on `2034c75`
(engine `2b5b775`; reported by the data-integrity lead at 17:58), and this time it ran my suite as it stands,
157 tests, with the fences and forged journals of this afternoon in it. No finding of mine is open; SEC-042 and
SEC-043 are residuals that still await the owner's written acceptance. For the owner's own trial I would say
yes, on local disks (APFS, Mac OS Extended) with a backup of the folders he adds: everything I could attack by
test or by forged journal holds on this commit in three builds. For anyone else, not yet, and for one reason
above the others: the second vendor has not read `87e69ab` or `2b5b775` (after 18:51), and three times today
that reader found what the rest of us, I included, had missed. Also not shown by any check: a real iCloud
placeholder, a real USB stick, power loss, the rendered windows and the real privacy prompts; and version 1
refuses every change on exFAT and FAT disks and on network shares. The gate's own last line stands: it is not
permission to distribute.** What follows is the text of 17:25 and earlier.
**17:25: on `2b5b775` (X5 fixed) my suite passes in all three builds (157
tests; plain, ThreadSanitizer, AddressSanitizer; no reports), with the fences and forged journals for `87e69ab`
and `2b5b775` in it (see Checked). No finding of mine is open. By the first reader's source read the class is
closed at `2b5b775` with nothing open beside it, and X5 is verified fixed by the data-integrity lead's test
(AS-050), which was seen failing on `87e69ab` first. What keeps the answer at "not yet": no full check has run
on `2b5b775` (the seventh is next); the second vendor has not read `87e69ab` or `2b5b775` (after 18:51; three
times today that reader found what the rest of us had missed, and by the owner's decision of 15:40 the tag does
not wait for it); SEC-042 and SEC-043 still await the owner's written acceptance. And version 1 now refuses
every change on a disk that cannot keep an item's identity or cannot rename without replacing: exFAT and FAT
disks, and network shares. That is the safe side, and the owner should know it before his trial.** What follows
is the text of 17:10 and earlier.
**17:10, correcting 16:25 below: the class was NOT closed at `53d615f`. The
first reader had found X1 there at 16:06 (recovery never used the strict cleanup rule), which I had not read
when I wrote the 16:25 text; see Mistakes. Opus's `87e69ab` (16:29) fixes X1 and X2 and refuses, by asking the
volume what it can do, every step on a volume that cannot keep an item's identity or cannot rename without
replacing (X4; this refuses network shares too). The first reader's source read of `87e69ab`: no open case of the
class; one new item beside it, X5: the volume question for a move opens the source item itself, so a preview
opens every item it would move, iCloud placeholders and special files included, which the contract says never
happens. Open; not a finding of mine; whether an open alone makes the system fetch a placeholder cannot be
decided in this repository. The sixth full check is green on `87e69ab` (17:07) and does NOT include any run of
mine on that commit: when it started I had run nothing on it (two orders a minute apart; I followed the later
one). My runs and fences for `87e69ab` are recorded under Checked once made; until that entry exists, nothing in
this file speaks for `87e69ab` except this paragraph.** What follows is the text of 16:25 and earlier.
**16:25: on `53d615f` my suite passes in all three builds (155 tests; plain,
ThreadSanitizer, AddressSanitizer; no reports). That commit answers the three points of 15:30 below by narrowing
what is claimed instead of trying to prove it: a new folder is "proved empty", not "made by the engine"; a copy
folder goes to the Trash only if what it holds is proved, inside the Trash action, to be empty or equal to the
step's source all the way down; a link's copy is proved equal on two non-blocking descriptors; a pipe at either
name is refused at once; and destinations on exFAT and FAT disks are refused before anything is made, because
the engine cannot check them safely yet. Whether that closes the class is for the first reader (reading now) and
the second vendor (after 18:51, by the owner's decision of 15:40 the tag does not wait for that read). My part is
three new fences in the source scans (see Checked) and the runs. Not reached by any test of mine, as before: the
seam cases themselves; they are the data-integrity lead's and the engine lead's tests. Open in the safety audit
and not mine: a move OFF an exFAT or FAT disk cannot be undone while the preview says it can (AS-049, Medium).**
What follows is the text of 15:30, 14:30 and 14:05.
**15:30: the class is still NOT closed, by the second vendor's read of `fa75120`.
My suite passes on that commit in all three builds (152 tests; plain, ThreadSanitizer, AddressSanitizer; no
reports), and that says less than it sounds: none of what is open is reached by my tests. Open, all found by the
two independent readers and none by me: (1) AC8, a folder the engine creates. `fa75120` checks that what it opened
is empty, this user's and new; that is freshness, not proof that it is the folder `mkdirat` made. A fresh empty
folder swapped in, then filled by someone else, is still sent to the Trash by the copy's cleanup. The same check
is also too strict for FAT and exFAT disks (one fixed mode, unreliable birth times) and would refuse the engine's
own folders there. (2) AC9, the copy of a link: a different link with the same text, swapped in after the compare,
is adopted without the full comparison. (3) The new link code opens two paths without the non-blocking flag, so a
pipe put there would make the run wait for ever with its lock held; that is a durability fault in my lane, and it
needs the test seam to show. I wrote "that commit closes the file, folder and link cases" here at 15:20; only the
file case (AC7) is closed. The engine lead posts a plan first, both readers agree to it, then code, retests and a
sixth full run. No tag.** What follows is the text of 14:30 and 14:05.
**14:30: the three cases below are fixed in `bc8fc33` (journal schema 4) and both
independent readers call them closed; one more of the same kind is open (AC7, the second vendor's again): the file
made for a copy is identified by name after its descriptor is closed, so a replacement in that instant would be
journaled as the engine's own. A small fix is with the engine lead. On `bc8fc33` my suite passes in all three
builds (152 tests; plain, ThreadSanitizer, AddressSanitizer; no reports), including forged copy volumes and
journals of schema 1, 2 and 3.** What follows is the 14:05 text. **14:05: the class is NOT closed.** The second vendor's independent read of
`0d432c9`, the engine of the fifth green run, found three more cases, by source: a replacement at the destination
can be recorded as a move's result and later trashed by undo (AC4); recovery adopts an item on another volume that
has the same inode number as the run's copy (AC5, on a line I had read and not filed); and Check Again uses one
list of added folders for a whole batch, so a folder removed mid-batch is still treated as added (AC6, in the path
of my SEC-055). No tag was set. They are with the engine lead, the data-integrity lead writes the deciding tests,
and a sixth full run follows. My guard for AC6 is in the suite as a known issue. What follows in this paragraph
was true of what I had found, not of the engine. As of 13:00 nothing is open in this review. The Info found at 12:30 (SEC-055: the
recovery sheet promised an undo that undo then refused, for an item or an original folder outside the added
folders) is fixed in `8017bf8` and `0d432c9` and retested at both ends. On `0d432c9`, the engine with the recovery
of failed steps (AS-038), the whole suite passes: 146 tests in 31 suites, no known issue. Both sanitizers were
clean on `8017bf8` (146 tests each); they were not run again on `0d432c9`, which changes one reporting file. What
"nothing open" is worth: findings were added after each of the four green runs of the release gate so far, the
last two (SEC-055 here, AS-038 in the safety audit) within half an hour of the fourth. The Low found at 11:05 (SEC-054: a folder move killed
during its copy left a hidden copy folder for good; the original was intact) is fixed in `6b0791a` and retested.
On that commit the whole suite passes (144 tests in 31 suites), both sanitizers report nothing, and the fourth full
run of the release gate was green at 12:14 (Fable). One more engine commit is on its way (a Low from the safety
audit, AS-038), and everything here has to be run again on it. Since 09:45 the kind of bug behind SEC-052 and SEC-053 (a fact is checked, the world changes, the action
relies on the old fact) was closed by construction: one place, `UserFiles`, makes every change to a user's file
(`e90f3e5`, completed in `5f75484`), and the acceptance read of `5f75484` by a second reader calls the class closed.
That verdict is theirs; mine is the fence that keeps it closed and the runs (see Checked and found clean). The one
Low from that read (a file stranded under a temporary name was recorded where it is, but Check Again could not
settle it) is fixed in `6b0791a` too, by the engine lead's and the data-integrity lead's account; I did not test it.
Keep the lesson of the morning: a High (SEC-053: recovery sent whatever the journal named as its temporary copy
to the Trash, so a forged journal entry got a never-added folder trashed at the next launch, with no click) and a
Medium (SEC-052) were found after three full greens of the release gate, the Medium by a second reader. Both are
fixed and retested. Read "nothing above Low open" as "nothing found yet", not as clean. Before that, every engine
finding in this review was fixed and retested, the last of them (SEC-048, Medium, found and fixed after 02:00)
against engine `694889c`, where the whole suite passed again: 116 tests in 25 suites. In Phase D, on the renamed tree with
the engine of 07:05 (`b216644`: the SEC-049 fix, the release pools and the one-transaction cancel), it is 126 tests
in 29 suites, all passing. With the undo preview and its follow-ups (`d6c82aa`, 08:25) it is 134 tests in 31 suites, all
passing, with no known issue left: SEC-050 and SEC-051, both found in that review, are fixed and retested. Both sanitizers were rerun on that engine at 07:05 local, jailed,
whole suite: ThreadSanitizer 126 of 126 with no race reports, AddressSanitizer 126 of 126 with no reports; and
again on the final engine `d6c82aa` at 08:30: 134 of 134 under each, no reports.

What I would stand behind: the mutation path and the root boundary. Moves are the kernel's no-overwrite rename
between verified folder handles, previews are bound to file identity, the journal is written and flushed before
each change, and killing the process at random points during apply, undo, a case-only rename and a cross-volume
copy (dozens of SIGKILLs per run) never lost, duplicated or half-copied a file, and undo always put things back.
A soak of 100,000 files over three cycles restored every file each time with descriptors flat. Memory: after the
engine lead's `19e9e17` it is flat for real, 1.8 MB allocated after each of the three cycles. Before that change
9 MB more stayed allocated after each cycle: the name lists of the folder listings, temporary objects that were
only freed when a thread went idle (measured; see the soak notes). My earlier "memory flat" rested on a measure
that could not tell.
The root escape found during this pass (SEC-044, High: a `..` hidden behind a combining character moved a file out
of the granted folder) was fixed at its cause within the hour and retested with its proofs, 3,200 fuzzed plans and
an apply-side fuzzer that catches it on the old engine and not on the new one; the syscall layer now also refuses
any name that is not a single component (SEC-046). Take that finding as a warning about how young this code is:
one night of fuzzing found a boundary break that review and 100 tests had missed.

What stops me: two residual risks wait for the
owner's written acceptance (SEC-042, SEC-043), the sandboxed build has been launched once by a script I have read
but not run, the app's own rename check still looks for a slash the old way (`AppModel.swift:667`, `RuleDrafts.swift:182`;
harmless, the engine refuses the bad case; should be fixed), and
nobody has used the app on real folders, which the release gate requires anyway. More fuzzing time before the
owner's trial would be well spent.

## Status

| ID | Title | Sev | Owner | Status |
|---|---|---|---|---|
| SEC-060 | The folder list (`roots.plist`) and the saved rules are read at launch without the owner and permission checks the journal makes (SR-D1): a support folder others can write, or a file owned by someone else, is used as it is. Today Apply, undo and recovery still stop at the journal's own check, so only the list and the previews are affected | Info | sonnet (files delegated to sonnet) | **open, by reading only** (no test yet); fix proposed to the chief 2026-12-15 as P-1 in SEC-059; v1 frozen, waits for a chief route |
| SEC-059 | Non-sandboxed build: whoever can write the support folder can add a folder to the list (plain bookmarks are accepted, and nothing ties an entry to this app) | Low | owner | **ACCEPTED by the owner 2026-12-15** (answer 5: both builds ship; also a Known limitation in the release notes). Cheap hardening PROPOSED to the chief (P-1 to P-3), not built |
| SEC-058 | The rule "every step on a volume that cannot be checked is refused" (X4) is not kept outside the gate and the mover. FOUND BY THE SECOND VENDOR in the source (18:56), not by me: recovery's removal of a leftover copy folder, undo of a tag, and undo's removal of a copy and of a folder it created never ask the volume. Reproduced by my test for the recovery path only, on a test-owned exFAT image: a move onto it is refused ("nothing was changed on it"), and one read of the journal then sends an empty, engine-named copy folder on it to that volume's Trash | Low (for the path proved: an empty folder of the engine's own; the tag path was proved by the data-integrity lead: undo removed a tag there) | opus | **FIXED `85fd7ee`** (the audit's AS-054), retested 20:07: the volume is asked inside the choke point and the tag store; `recoveryChangesNothingOnAVolumeItCannotCheck` passes without its wrapper (the folder stays and the step names it); held from the list of changes by `everyChangeAsksTheVolumeAtTheChangeItself`. Was open at the tagged `2b5b775` |
| SEC-057 | Undo takes a file on ANOTHER disk for this run's copy: the journal knows the copy of a cross-volume move by volume number and inode, and a different disk that comes up in the same place can carry both numbers on a file of its own. With that disk's folder added again, undo sends its file to its Trash, restores the original and reports a clean undo | Medium | opus | **FIXED `85fd7ee`** (the audit's AS-052), retested 20:07: an item is known by its volume's UUID and its inode. `undoAfterAnotherDiskCameUpInTheSamePlaceLeavesItsFileAlone` passes without its wrapper in four runs (plain twice, ThreadSanitizer, AddressSanitizer), volume number and inode colliding in each: undo is refused, the other disk's file stays, and with the first disk back the undo completes. Was open at the tagged `2b5b775` (found 18:40) |
| SEC-056 | `UserFiles.makeFolder` creates a folder with `mkdirat` and then opens it by name: a directory put at that name between the two calls is adopted as the folder the engine made (the folder sibling of the second vendor's AC7). For the top of a folder copy the adopted directory is journaled as the copy target, and a failed copy then sends it, with whatever it holds, to the Trash | Low | opus | the second reader's AC8 (same finding, posted first). **Narrowed, not closed**, in fa75120: the opened handle must be an empty, new folder of this user's, which bounds the harm but does not prove the folder is the one that was made; the second vendor keeps it **open** (a fresh empty folder swapped in and then filled is still trashed by cleanup), and the mode and birth-time tests are too strict for FAT and exFAT disks. A plan is being agreed (15:30). **18:45:** done in `53d615f` and `87e69ab`: the claim is narrowed to "proved empty", and what a copy folder holds is accounted for on the child's own descriptor before it goes to the Trash; the first reader reads AC8 as closed as narrowed at `2b5b775`; the second vendor has not read those commits yet. Held here as closed as narrowed, pending that read |
| SEC-055 | The recovery report and Check Again take a journal-named place without asking whether it is inside the added folders: for an uncertain step whose item sits outside (forged journal, or a folder since removed from the app) the sheet offers "Check again, then Undo can put it back" and Check Again records the step as done there. Undo then refuses, so nothing on disk changes | Info | opus | **fixed** 8017bf8 + 0d432c9, retested 13:00 (a place outside: not found, not offered, "not inside the folders you added", nothing recorded; the folder the item came from no longer added, the end the second reader found: not offered, the sheet names that folder and says it must be added again; once it is added again the step is offered and undo puts the item back) |
| SEC-054 | A cross-volume move of a FOLDER killed during the copy leaves its hidden copy folder (up to the full size of the folder) in the destination for good: recovery cannot prove what is inside is its own, leaves it, and no later launch looks again. The original is intact and the step names the place | Low | opus | **fixed** 6b0791a, retested 11:40 (found 11:05 at `5f75484`: 5 of 8 kills left 44 to 96 MB; on `6b0791a` 0 of 12 kills leave anything hidden, and in 7 of 8 the copy folder is in the destination volume's Trash with its copy; a failed copy leaves nothing either). ONE LIMIT STAYS, ACCEPTED FOR v1 by the chief 2026-11-28 23:50 and BY THE OWNER IN WRITING 2026-12-15 (answer 3; the post-v1 fix stays in BACKLOG): killed before the copy folder's (or the empty copy file's) identity is journaled, the engine's EMPTY copy folder is left and named; closing it is post-v1 (BACKLOG P1, P2); requirement SR-I12 |
| SEC-053 | Recovery sends whatever exists at the journal's `temp_path` to the Trash, with no identity, containment or name check: a forged interrupted entry gets a never-added file or folder trashed when the journal is next read (at launch) | **High** | opus | **fixed** 38bda54, retested 09:45 (the forged entry gets nothing trashed, outside or inside the added folders; found 09:24 in the journal-side sweep, and independently by astra as R5) |
| SEC-052 | Undo's cross-volume cleanup sends the "verified copy" to the Trash without asking whether it is inside the added folders: a forged journal entry gets a never-added file trashed (the tampered-journal side of AS-028) | Medium | opus | **fixed** a07ce18, retested 09:30 (preview promises 0, undo restores 0 and says why, the never-added file stays) |
| SEC-051 | The undo preview promises a step that undo then skips when the item is locked or a folder is read-only (the shared check does not look at whether a place may be changed) | Low | opus | **fixed** 64e523c + d6c82aa, retested 08:25 (all 5 cases blocked in the preview; fuzzer with locks and read-only folders: about 900 runs, 0 over-promises; read-only but movable things still put back) |
| SEC-050 | Undo and its preview look at a journal-supplied path before asking whether it is inside the added folders: with a tampered journal the reason shown depends on whether an outside file exists | Info | opus | **fixed** 76c2a8d, retested (same answer whether the outside file exists or not; containment is decided from the path alone, first) |
| SEC-049 | Previews that are never applied stay in memory: the engine keeps every issued preview (up to 4,096), about 1.2 KB per file each | Low | opus | **fixed** ebf62ef, retested (`AbandonedPreviewTests`: 53 MB -> 4.8 MB for 24 abandoned previews; `PlanAuthorityFieldTests` green before and after) |
| SEC-044 | Root escape: a `..` hidden behind a combining mark is honored by the kernel, unseen by the engine | **High** | opus (+ sonnet) | **fixed** 2377c23, retested (proofs, 3,200 fuzzed plans, apply-side fuzzer). App-side rename check: sonnet, not yet verified |
| SEC-040 | "Inside" checks are grapheme-based: names starting with a combining mark defeat them | Medium | opus | **fixed** 2377c23, retested |
| SEC-046 | `FileOps` accepts multi-component names: no last-line check at the syscall (SR-B5) | Low | opus | **fixed** 711c28f, retested (`FileOpsNameGuardTests` green; `RENAME_RESOLVE_BENEATH` added with a fallback) |
| SEC-041 | Regex budget is wall-clock: a busy machine refuses a harmless preview | Low | opus | **fixed** 4eb7b42 (thread CPU time), retested |
| SEC-045 | The operation log grows without bound (never pruned or checkpointed on purpose) | Low | opus | **fixed** 9cb5950 (90 days, newest 200, never an uncertain run; WAL truncated and capped), retested |
| SEC-042 | Trash is detect-after, not prevent: a parent swapped in the last microseconds trashes the wrong item | Low | owner | residual, **ACCEPTED by the owner in writing 2026-12-15** for v1 (answer 1) |
| SEC-043 | Tagging a hard-linked file also tags its other names outside the root | Info | owner | residual, **ACCEPTED by the owner in writing 2026-12-15** (answer 2: tagging stays as macOS does it) |
| SEC-008 | Folder summary trapped on Int64 overflow (sparse files) | High | opus | **fixed** fb3832c, retested |
| SEC-001 | `FileManager.moveItem` replaces a file created mid-move | High | opus | **fixed** 19745c8 + 8cb4229, retested |
| SEC-007 | Trash and tag acted on a path string after an fd check | Medium | opus | **fixed** 8cb4229, retested (residual: SEC-042) |
| SEC-020 | Journal not durable across power loss | Medium | opus | **fixed** 9491444, by inspection (cannot cut power) |
| SEC-021 | PID-based liveness; recovery only on read | Medium | opus | **fixed** 9491444, retested |
| SEC-002 | Preview not bound to file identity | Medium | opus | **fixed** f95650c / 319c2f0 / 19745c8, retested |
| SEC-036 | No sandbox, entitlements or hardened runtime | Medium | sonnet | **fixed in build config** e6f3649; sandboxed build never run (see Not checked) |
| SEC-004 | App-side protected-path guard bypassable | Medium | sonnet | **fixed** 00b3c97, retested on the engine guard (but see SEC-040) |
| SEC-009 | Regex bounded per match but not per plan | Low | opus | **fixed** 338d0ac, retested (was confirmed first: 300 names x 12 ms = 3.7 s at f06b584) |
| SEC-022 | SQLite open and support directory not hardened | Low | opus | **fixed** 9491444; DEFENSIVE flag waived (SR-D3 amended: not callable from Swift) |
| SEC-023 | Cross-volume copy path-based, unsynced, xattrs unverified | Low | opus | **fixed** 15187bd, retested |
| SEC-024 | Dataless materialization not disabled | Low | opus | **fixed** af43b63, by inspection |
| SEC-025 | Interrupted undo misreports | Low | opus | **fixed** 9491444, retested |
| SEC-035 | Release build compiled with `-enable-testing` | Low | opus | **fixed** 15e5f40, retested |
| SEC-031 | Resource fallback walks argv[0]'s parents in release | Low | sonnet | **fixed** 4808f9a, verified in source |
| SEC-032 | Inspector Quick Looks hostile files on selection | Low | sonnet | **fixed** 4808f9a (preview on request by default) |
| SEC-037 | `bundle.sh` splices environment into Info.plist | Low | sonnet | **fixed** 4808f9a, verified |
| SEC-038 | Release binary carried the mock engine | Info | sonnet | **fixed** 4808f9a: 0 `MockEngine` strings in a release build |
| SEC-048 | Undo trusts the journal for its sources: a forged entry pulls a never-granted file into a root | Medium | opus | **fixed** 99873c7, retested (both forged-entry tests green, full suite 116/116) |
| SEC-047 | `scripts/sandbox-test.sh` runs against the real app's container and kills any running instance | Low | sonnet | **fixed** 5cac8ca, verified by reading (own bundle id and container, `pkill -x` on the test executable only, real-folder probes removed); one cleanup nit left |
| SEC-026 | A busy rejection consumes the plan | Info | opus | **fixed** 3463ee1 (lease taken before the plan is consumed; busy leaves the preview valid) |
| C-001 | Debug driver / mock env switches in release | (High) | sonnet | **verified fixed** 9134303 |

## Open findings

### SEC-060 The folder list and the saved rules are read without SR-D1's checks — Info (open, BY READING ONLY; fix proposed as P-1 under SEC-059)
Found 2026-12-15 while writing SEC-059, on code equal to `release-gate-green-7`.
- **Where.** `RootAccess.load()` (`Sources/SquaredAwayCore/RootAccess.swift:262-279`) reads `roots.plist` through
  `PrivateFiles.readBounded` (`:352-378`), which refuses links, special files and oversize files but asks neither
  who owns the file nor who may write it, and does not look at the support folder at all.
  `PrivateFiles.ensureDirectory`, which does check the folder (`:327-348`), runs only when the list is SAVED
  (`:283`). `RuleSetStore.loadAll()` (`RuleSetStore.swift:44-80`) checks that the rules folder is a folder, not
  its owner or mode, and reads each set the same way. At launch the app restores the list first
  (`Sources/SquaredAwayFiles/Model/AppModel.swift:285`), before anything opens the journal.
- **Effect, by reading.** With a support folder writable by group or others, or a list or rule file owned by
  another user, the list and the rules load as they are and previews run on them. The first Apply, undo or
  recovery opens the journal, whose SR-D1 check (`OperationLog.swift:245-252`) refuses such a support folder, so
  on today's code nothing on disk changes; the user is told late, at Apply, and about the journal. SR-D1 says
  "refuse to run" for this folder, and two of the three files read from it do not. Info: no change to a file is
  reachable, only what the list and the previews show. No CWE fits closely; nearest CWE-732.
- **Not confirmed by a test.** What would confirm it: a test that makes a temporary support folder 0777 with a
  valid list and calls `restoreRoots()` (expected on today's code: the folder is granted). Not written, not run;
  it waits with P-1 for a route, as v1 is frozen.

### SEC-059 Non-sandboxed build: whoever can write the support folder can add a folder — Low (ACCEPTED by the owner 2026-12-15)
**Accepted limitation, dated 2026-12-15.** The owner ships both builds (`docs/OWNER_DECISIONS.md`, "Owner answers
(2026-12-15)", answer 5, which overrules my sandbox-only advice). This is the weakness of the build without the
sandbox, accepted in writing; it also goes into Known limitations in the release notes (grok's file).
- **What it is.** The list of added folders is `roots.plist` in the support folder
  (`~/Library/Application Support/SquaredAway Files/`). Each entry holds a path and a bookmark, and only a resolved
  bookmark is a grant (`RootAccess.swift:16-22`). In the sandboxed build the bookmarks are security-scoped, which
  only this app can mint, and the kernel sandbox keeps the app to folders the user picked, so a forged entry gives
  nothing. In the non-sandboxed build neither holds: it is signed with no entitlements (`scripts/bundle.sh:123`),
  `makeBookmark` falls back to a plain bookmark when a scoped one cannot be made (`RootAccess.swift:215-225`),
  `restoreRoots` accepts an entry marked `scoped: false` (`:227-235`), and any process can make a plain bookmark
  for any folder it can see. So a process that can write the support folder can add a folder of its choice, and
  it shows in the sidebar as if the user had added it. CWE-345.
- **Who can.** The support folder is 0700 and the user's own (SR-D1), so: any process running as the user without
  a sandbox, and root. Another local account only if the folder has been left writable to others (see SEC-060).
  Sandboxed apps of the same user cannot write it.
- **What it reaches (by reading; no test of the whole chain).** (1) The added folder is listed and can be
  previewed; nothing in it changes unless the user applies a preview (invariant 1). (2) With a forged journal as
  well (the journal forger of `docs/THREAT_MODEL.md`), recovery at launch can act inside that folder without a
  click, but only by the SR-I5 rule: an engine-named leftover folder, in place, empty or with one regular file,
  goes to the Trash; nothing is deleted. (3) Undo of a forged run needs the user's click, and moves or trashes
  only, never overwrites. All of this the attacking process could do to those files itself, with the user's own
  rights; what it gains is the app's name on the act and the user's trust in the preview. Low, not Medium: it
  needs code already running as the user (out of scope in the threat model, which names the sandboxed build as
  what narrows it), and the user still sees and applies every change except that one SR-I5 Trash.
- **Proposed hardening, to the chief, 2026-12-15. PROPOSED ONLY: nothing is built, and v1 is frozen, so each item
  waits for a chief route after the trial.**
  - **P-1, cheap; closes SEC-060; does NOT close this finding.** Make the launch reads keep SR-D1, as the journal
    already does (`OperationLog.swift:245-264`). In `RootAccess.load()` and `RuleSetStore.loadAll()`: before
    reading, `lstat` the support folder (and the rules folder): a real folder, owned by `getuid()`,
    `mode & 0o022 == 0`. After opening each file (`readBounded` already opens with `O_NOFOLLOW`), `fstat` the
    descriptor: owned by `getuid()`, `mode & 0o022 == 0`, `st_nlink == 1`. On a failure refuse, change nothing (no
    `chmod` repair on a read), and say which check failed, for example "the saved folder list was not used: its
    folder can be written by other users" (the words exist in `PrivateFiles.describe`). About 20 lines in two
    files sonnet owns. Tests, mine, after the route: a temporary support folder made 0777 with a valid list, a list
    file made 0666, a list file with a second hard link: each refused and the file unchanged; a file owned by
    another user cannot be made here without root, so that case stays by reading. Buys: another local account,
    or a loose permission left by a restore or a migration, can no longer supply the folder list or the rules.
    Does not buy: anything against a process running as the user, which is the accepted limitation.
  - **P-2, cheap in code, needs a probe first (SUSPECTED, not confirmed).** If a non-sandboxed, signed app's
    security-scoped bookmarks are bound to that app (another process cannot mint one the app will resolve, and one
    changed byte fails), a release build could grant only `scoped: true` entries and stop falling back to plain
    bookmarks; a forger would then need to run code as this app. Doubts: the non-sandboxed build carries no
    entitlements, so its bookmarks are probably all plain today; it may need
    `com.apple.security.files.bookmarks.app-scope` as well, and whether that does anything outside the sandbox is
    exactly what is unknown; and entries saved before the change would drop at the next launch (the user adds
    those folders again). What would confirm it: a throwaway probe in a temporary folder, under one MACHINE slot,
    ad-hoc signed (no certificate, no Keychain change by us): mint a scoped bookmark with and without the
    entitlement, resolve it from a second binary with another signature, flip one byte and resolve again. An
    ad-hoc probe is a hint only; the real answer comes with the owner's Developer ID build. If the binding does not
    hold, P-2 is dropped and the limitation stands as written.
  - **P-3, words only.** In the release notes and the trial, one sentence: "If a folder you did not add appears in
    the list, remove it and do not apply anything in it." grok's files, through the chief.
  - **Considered and not proposed (not cheap):** a keyed check over the list with its key in the Keychain (touches
    the Keychain and signing, a lost key loses every folder, and same-user processes meet only a Keychain prompt);
    keeping the list in the journal (same folder, same writer); asking the user to confirm the list at each launch
    (noise that teaches people to click through).

### SEC-057 Undo takes a file on another disk for its copy when volume number and inode collide — Medium (FIXED 85fd7ee, retested; found 18:40 on the tagged engine 2b5b775)
**Retest, 20:07, `85fd7ee`.** The same test without its wrapper, the numbers colliding (16777245 and 18 on both
disks) in all four runs: with the other disk in place and its folder added again, undo promises 0 steps and
restores 0, the step does not read undone, and the other disk's file is where it was. Then the first disk is
brought back: undo restores 1, the copy leaves the disk, the original is back at its place. What follows is the
finding as written at 18:45.

**What.** Since `bc8fc33` the journal knows the copy of a cross-volume move by volume number and inode. Both mean
something only while the disk stays mounted. A probe outside the app (18:36, two test-owned images prepared by the
same steps, mounted one after the other): both came up as volume 16777241, and the same three items had inodes
16, 17 and 19 on both. So the pair names the same-placed file on another disk just as well.

**Proof.** `undoAfterAnotherDiskCameUpInTheSamePlaceLeavesItsFileAlone` (CrossVolumeTests), jailed, engine
`2b5b775`, two test-owned images, two runs with the same result. A file is moved onto disk A (the copy: volume
16777245, inode 18). A is detached and a different image B is attached at the same mount point, with a file of
its own, of the same name, at the same path (inode 18 after two other files were made; volume 16777245 again).
At the next launch the folder on B does not come back as added by itself and undo promises nothing: good, and
the test requires it. Once the folder is added again, as someone holding the "same" stick would do: undo
promises the step, puts the original back, sends B's own file to B's Trash as "the copy", and reports restored
1, skipped none; the step reads "undone" with no message.

**Impact.** A file this run never made, on a disk it never wrote to, goes to that disk's Trash, and the record
says a clean undo. It is not destroyed. It needs another disk in the same place (the same volume name gives the
same path), the folder added again, and a same-named file at the same path with the same inode. The last is
ordinary for two sticks filled the same way, for instance by this app moving the same first file onto each.

**Why Medium.** The wrong item is acted on without a word, in plausible use of two like-named sticks; it is
recoverable and needs several things at once. It is the opposite direction of the audit's AS-051 (the SAME disk
under a NEW number is not recognised, found by the data-integrity lead by test at 18:03) and has the same root.

**The same thing in the audit, and a worse case there that is not mine.** The data-integrity lead ran the same
scenario in the same minutes and posted first (18:40): the audit's AS-052, case A, is this finding; the team name
is AS-052. Her case B I have not reproduced: a move OFF the disk, undone with another disk in its place, nothing
arranged (the two disks prepared the same way): undo reports restored 1, the other disk's file is untouched, and
the run's file is no longer where the move put it on the Mac, while the original sits in the unplugged disk's
Trash. Where the Mac's copy went she showed at 18:45: it is in the Trash of the Mac's volume, so nothing is
destroyed in either case, and that is seen, not assumed. That case needs no arranged numbers and takes the
user's own file out of view, so it weighs more than what I proved; she ranks it Medium and flagged it for the
chief, and if AS-052 is ranked High this finding goes with it, because the root is one. Her contrast run also
shows the cause: when the place came back under another volume number, the preview blocked the step and undo
refused; the engine is wrong exactly when volume number and inode both collide. Whether they collide depends on
the number the system hands out, so a run of either suite's test only counts when its note says they did. What my test adds
to hers: launched as the app launches, the folder on the other disk is NOT restored from its bookmark, and undo
offers nothing until the user adds that folder again.

**The fix must guarantee** that the copy of a cross-volume move is known by something that survives an unplug and
differs between disks (the volume's UUID, journaled and required), or that undo refuses and says where the copy
may be. Wording the message alone answers AS-051 and not this. Undo also does not compare the copy with the
original it is about to restore (the first reader's point 7 of 15:20, not placed yet); that comparison would have
refused this case as well. Not tested by me with a swapped disk: the same pair of numbers as used for the
temporary copy folder and in recovery.

### SEC-056 A folder the engine creates is identified by name, not by its creation — Low (the second reader's AC8; narrowed in fa75120, still open)
**15:30.** `fa75120` makes `makeFolder` check, on the handle it opened, that the folder is empty, this user's, no
wider in mode than asked and new. The data-integrity lead's tests drive it through a seam (a folder holding a file,
and an empty but older folder, each put at the name): refused, left as it was, nothing journaled. Two things are
wrong with it, both found by the independent readers. It is freshness, not proof: another empty folder made in
that instant passes, and if something is then put into it, the copy's cleanup still sends it to the Trash as "the
journaled target" (the second vendor's deciding case; AC8 stays open). And the mode and birth-time tests would
refuse the engine's own folders on FAT and exFAT disks and on servers with another clock. My own fix direction of
14:45 was the birth-time test, so that part of it was wrong. *As written at 14:45:*
**This is the second reader's AC8, not a new finding.** The second reader posted it at 14:39, with the same three
callers and the same fix, a few minutes before my line; I had not read the board since 14:40 when I wrote mine.
The ID stays here only so that this file points at it; AC8 is the name the team uses. The same post has AC9, which
I did not see: the copy of a LINK has no target made first, is copied and compared by path, and is then identified
by name, so something put at that name after the compare is adopted and published as the copy. And the
data-integrity lead's control for AC7 showed that the file case was worse than a Trash move: with the old lines put
back in a scratch copy, the other file's bytes were overwritten by the original's. Take the "Low" below with that
in mind for the folder case: it is my reading, nobody has run it.
**What.** `UserFiles.makeFolder` (`UserFiles.swift:187`) creates the folder with `mkdirat` (`:192`), then opens it
by name (`:195`) and returns the identity of whatever that open found (`:198`). A directory put at that name
between the two calls is taken for the folder the engine just made. It is the folder sibling of the second vendor's
AC7, which was the same thing for a file and was fixed in `66266e2` by reading the identity from the descriptor
that created the file. A folder has no such descriptor: macOS cannot create a directory through `open`.

**Not reproduced.** The window is two system calls with nothing between them. Showing it needs a test hook between
`:192` and `:195`, as AC7's guard has. This is a finding from reading; the three effects below are read too.

**The three callers.**
1. `FileOps.swift:568`, the top of a folder copy (made first since SEC-054, and journaled as the copy target before
   anything is copied into it). This is the harmful one. If the adopted directory already holds something, the copy
   fails its compare, and the discard of the copy folder passes the contents rule, because the one thing inside IS
   the journaled target: the copy folder goes to the Trash with that directory and everything in it.
2. `FileOps.swift:545`, the copy folder itself: the copy is written into the adopted directory. Its later removal is
   still held by the contents rule.
3. `FileOps.swift:602`, a destination folder the run creates: journaled as created by the run; undo sends it to the
   Trash only if it is empty.

**Severity: Low.** Whoever does this must be able to write inside the user's folders (inside the engine's own
hidden copy folder for case 1) and hit an instant between two calls; nothing is deleted, the Trash is the worst
outcome. It is filed because it is the same kind the class is about: an identity taken as proven that was read by
name after the fact. Neither independent reader raised it; one counted the folder as proven "by the handle that
made it", and no handle makes a folder.

**Fix direction.** There is no descriptor from the creation, so prove freshness on the opened handle before
returning it: the directory must be empty, owned by this user, and born no earlier than a time read just before
`mkdirat`. A directory moved in from elsewhere keeps its old birth time and fails; a fresh empty directory that
someone else made in that instant is no different from the engine's own. Otherwise refuse and leave it.
**Check:** a hook between the two calls, and a test that puts an older directory holding a file at the name there:
it must be refused, left in place and never journaled. My seam fence must be told the hook's name.

### SEC-055 The recovery sheet does not ask "inside the added folders?" — Info (FIXED 8017bf8 + 0d432c9, retested)
**Both ends closed (13:00 local, engine `0d432c9`).** The second end, described below, is fixed in `0d432c9`: when
the place an item must go back to is outside the added folders, the step is not offered and the sheet says where
the item is and that "Undo can put it back only once the folder it came from (<folder>) is added again; add it,
then Check Again." Retested with the wrapper removed: not offered, the folder named, the undo preview promises 0,
undo restores 0, nothing moved. And the way back, so the fix is shown not to block too much: with that folder
added again the step is offered, Check Again settles it, the undo preview promises 1 and undo puts the file back
where it came from. Whole suite on `0d432c9`: 146 tests in 31 suites, pass, no known issue.
**Fix and retest (12:45 local, engine `8017bf8`, committed sources, jailed).** The report now asks the containment
question from the path alone before it looks at any place (old place, new place, temporary name, recorded Trash
place, the verified-copy note); a place outside is remembered and not looked at; Check Again asks again before it
records. Retested with the same three forged shapes, the known-issue wrapper removed: the sheet lists "not found",
does not offer Check Again, says "It may be at <path>, which is not inside the folders you added, so it was not
looked at. Add that folder again, then Check Again."; after Check Again the step still needs recovery; the undo
preview promises 0, undo restores 0, the never-added file is untouched.

**The other end (found by the second reader's read of `8017bf8`, shown by my test at 12:42; fixed in `0d432c9`).** The fix in `8017bf8`
covers the places the sheet looks AT. It does not cover the place undo would have to put the item back TO. A move
between two added folders, the step left uncertain, then the folder the item came from removed from the app: the
sheet finds the item at its destination (inside, so looking is right), offers Check Again and says "the step
finished. Check again, then Undo can put it back." Check Again records it done there, which is correct. Undo then
refuses, because the old place is not inside the added folders; its preview promises 0. Nothing is moved; this is
required by the test (`recoverySheetDoesNotPromiseUndoIntoAFolderThatIsNoLongerAdded`). The known issue is the
sentence: it must say that the folder has to be added again before Undo can put the item back. No journal path is
forged in that test; only the step's state is set, to stand for an uncertain step. Info, with the engine lead.
*As found:*
**What.** For a step the engine could not prove, the recovery report (`RecoveryReporting.swift:43`) looks for the
journaled item at each place the journal names (the original place, the destination, the temporary name, the
Trash place) and lists where it finds it. When it is at exactly one of them it offers Check Again with "Check
again, then Undo can put it back", and Check Again (`:14`) records the step as done at that place. Neither asks
whether the place is inside the folders added right now. Undo and its preview do ask, from the path alone and
before looking at anything (SEC-050, `OperationUndoer.swift:115`), so the sheet promises something undo then
refuses, and the journal ends up with a step recorded as done at a place outside the added folders.

**Shown** on committed sources at `6b0791a`, jailed (`forgedUncertainEntryCannotUseCheckAgainToPullAnOutsideFileIn`):
an ordinary one-step run, then that entry forged three ways to "needs recovery, the item is this never-added file
(with its true identity)": as a rename stranded at a temporary name, as a move that reached its destination, and
as an item in the Trash. Each time the report listed the never-added file's path as the item's place and offered
Check Again; Check Again left the step "done" at that path. Then, each time: the undo preview promised 0, undo
restored 0, and the never-added file was untouched with its content. So the safety property holds; that part of
the test is required, not a known issue.

**Without a forger.** The same promise is made for a genuine uncertain step whose item is in a folder the user has
since removed from the app: the sheet says Undo can put it back, and Undo says it is outside the folders that were
added.

**Severity: Info.** Nothing on disk can change through this: every action still goes through undo's own check
and the choke point. What is wrong is a sentence that is not kept and a journal row that points outside. It is the
kind SEC-050 was (decide containment from the path, first), fixed there and not in this sheet. Found because my
suite had no test at all that called Check Again or the recovery report; the lesson of SEC-048 (list every place
the journal is read) had one more place.

**Fix direction.** In the report, ask the containment question from the path alone before looking at a place, as
`requireInside` does. A place outside is not looked at, is not offered for Check Again, and the explanation says
to add that folder again. Check Again records no place outside the added folders. **Check:** the test above; the
two expectations about the offer and the recorded place are a known issue until then.

### SEC-054 A killed folder copy leaves its hidden copy folder for good — Low (FIXED 6b0791a, retested)
**Fix and retest (11:40 local, engine `6b0791a`, committed sources, jailed).** The top of a folder copy is now made
through the choke point and its identity journaled before anything is copied into it, as for a file, so recovery
can prove a half-copied tree is the engine's own and sends it, with its copy folder, to the Trash. Retested with
the same kill: 12 kills over two runs, no hidden copy folder left in the destination in any of them (on `5f75484`:
5 of 8). In the run that also looks into the destination volume's own Trash (8 kills), 7 fell after the copy
folder existed, and in all 7 it was in that Trash holding its copy (12 of 12 files, 96 MB) with the step saying
"The unfinished copy at <path> was moved to the Trash"; 1 fell before any copy folder existed. The original was
intact at its place every time. The failed copy is covered too: a folder holding a pipe comes back as a failed
step and leaves nothing hidden (`folderHoldingAPipeMovedToAnotherVolumeComesBack`). The refusal sentence now says
"cannot prove is its own" where that is the reason. Two limits remain, both small and both stated on the board:
killed in the instant after the top of a copy is made and before its identity reaches the journal, the copy folder
is left holding that one empty item (not hit in 12 kills; the test allows exactly that and fails on any leftover
holding copied data); and a link has no target made first, but a link copy is too short to interrupt in a test.

**The first limit, as it stands on 2026-11-29 (engine `85fd7ee`, unchanged).** The engine lead saw it once, in a
loaded whole-suite run he reported at 19:46: an engine copy folder left after a killed copy (2 of 6 kills). The data-integrity
lead then showed both stops without timing in the safety suite (20:49 and 21:54): stopped after the copy folder
was made and before its identity was journaled, and stopped after the empty copy file was made inside it and
before the file's identity was journaled, the next launch leaves the folder, names it in the step's message, and
the launch after that does the same. The chief decided at 23:50: accepted for version 1 (option (b)); the
engine's removal of such a folder is post-v1 (`docs/BACKLOG.md` P1; the file case is P2, because recovery cannot
prove by identity that the empty file is the engine's and needs its own rule). What that means for a person: after
a crash or force quit in that instant, an empty hidden folder named `.squaredaway-partial-…` stays in the
destination folder until removed by hand; the history names its full path; nothing of theirs is touched.
My suite before this: the folder kill test allowed it, the FILE kill test did not (see "Mistakes of mine"). Now
both ask the same, and `aStopBeforeAnIdentityIsJournaledLeavesOnlyWhatTheKillTestAllows` holds the rule on what
the engine really leaves: at both stops the step is skipped, the original intact, nothing under the final name,
exactly the engine's folder left (empty, or holding the one empty file), the message "Interrupted while copying;
the original was not moved. Something is left at <full path>; it was not removed because it cannot be proven to
be this app's own unfinished copy." (first stop) or "… it was not removed (<full path> holds something this app
cannot prove is its own, so it was left where it is.)" (second stop); undo afterwards leaves the original and adds
nothing hidden. That test also fails if a later engine stops leaving the folder, which is the signal to take the
allowance out again. Random kills on this engine by me: 162 file copies, 28 folder copies, the instant not hit
once on an idle machine.
*As found:*
**What.** A FOLDER being moved to another volume is copied into the engine's own hidden folder,
`.squaredaway-partial-<run>-<step>`, in the destination folder. If the app dies during the copy, the flush or the
compare (force quit, crash, power), that hidden folder stays, holding the part or the whole of the copy. At the
next launch recovery settles the step correctly ("skipped: Interrupted while copying; the original was not moved"),
asks the choke point to send the copy folder to the Trash under the rule "only if it holds nothing", is refused
because the copied tree is inside, and leaves it. Nothing removes it later: the step is settled, so no later launch
looks again, and undoing a skipped step does nothing.

**Why folders and not files.** Since `5f75484` a regular file is copied into an empty file that the choke point
makes first and whose inode is journaled before any byte is written, so recovery can prove a half-written file is
the engine's own and send it and its folder to the Trash (`Recovery.swift:102`, `.atMost`). A folder or a link is
copied whole and journaled only once verified, so until then the journal holds no identity for what is inside and
the rule is "nothing" (`.nothingBut([])`). The same holds for a copy that fails without a kill (disk full).

**Shown** on committed sources at `5f75484`, jailed, on test-owned disk images
(`killMidFolderCopyKeepsTheOriginalAndTheStepNamesWhatIsLeft`): a folder of 12 files, 96 MB, with one inner folder,
moved to a second volume by a child process that is killed at a random moment in the first 70% of the move (the
whole move takes 0.36 s). Four kills, four leftovers: once 6 of the 12 files (44 MB), three times all 12 (96 MB:
the kill fell in the flush or the compare, after the last byte). Each time the original was intact at its place,
nothing carried the final name, nothing went to any Trash, and the step said: "Interrupted while copying; the
original was not moved. Something is left at <full path of the copy folder>; it was not removed (<that path> holds
something this step did not put there, so it was left where it is.)". After Undo and one more launch the folder was
still there, every time.

**What is right, and required by the test:** the original is intact, no partial copy carries the final name,
nothing is sent to the Trash without proof, and the step's message names the leftover by its full path.

**What is wrong.** (1) The leftover is hidden (its name starts with a dot, so Finder does not show it), as large
as the folder being moved, and stays until the user finds it and removes it by hand. Trying the same move again
makes a new copy folder beside it, so on a nearly full disk the second try can fail for want of the space the first
one still holds. (2) The reason is not true as written: the folder holds exactly what this step put there; the
engine cannot prove it, which is a different sentence.

**Changed by.** At `1850f30` recovery sent its own proven copy folder to the Trash whatever it held (the SEC-053
fix). `5f75484` narrowed that on purpose (F2, AS-030: a folder holding something the engine cannot prove is left
alone), which is the safe side; this is the cost for folders. For a regular file nothing changed: the file kill
test still requires no hidden leftover and finds none. (True when written. Since 2026-11-29 the file kill test
allows the one empty leftover described above, as the folder test does.)

**Severity: Low.** Nothing is lost and nothing is acted on without proof. The cost is disk space, a hidden folder
and one misleading sentence. It is not part of the "acts on a path" class and does not reopen it.

**Fix direction (the engine lead's choice).** Give recovery the same proof it has for a file: make the top of the
copy through the choke point first and journal its identity before anything is copied into it, so a partial tree is
provably the engine's own and can go to the Trash with its folder. Say "this app cannot prove it is its own
unfinished copy" where that is the reason. Second best: keep leaving it, and show the leftover and its size where
the user will see it. **Check:** the test above. Its last expectation (nothing hidden is left) is recorded as a
known issue, marked intermittent because a kill can also land before the copy folder exists; remove the wrapper
when it is fixed.

### SEC-053 Recovery trashes whatever the journal calls its temporary copy — High (FIXED 38bda54, retested)
**Fix and retest (09:45 local, engine `38bda54`).** Recovery now removes a leftover only when all of this holds:
it is inside the folders added right now, judged from the path alone, and not protected; it is in the
destination's own folder under the engine's temporary name for this run and this step; and it is a folder whose
identity was journaled for this step before any byte was copied into it (a new journal column, schema 2; cross-volume
copies are now made inside that folder). Otherwise it is left where it is and the step's message says so. A plain
read of the journal has no grants and touches no user file. Retested with the same forgery: after one read of the
journal the never-added folder and its file are still in place, and the step says "Something is left at ...; it was
not removed because it cannot be proven to be this app's own unfinished copy." Second forgery, aimed where the
containment question is answered yes: an ordinary folder INSIDE the added folder, named as the temporary copy with
its true identity written into the new column: left alone too (the name is not the engine's). Whole suite on
committed sources at `38bda54`: 137 tests in 31 suites, all pass, no known issue. Not rerun on this commit by me
yet: sanitizers. *As found:*
**What.** `Recovery.settle` (`Sources/SquaredAwayCore/Recovery.swift:35`), settling a cross-volume move that was
interrupted while the original is still in place: `if let temp = e.tempPath, FileIdentity.exists(temp) { _ = try?
FileOps.trash(temp) }`. Whatever exists at the journal's `temp_path` goes to the Trash. Nothing asks whether it is
the engine's own partial copy (no recorded identity is compared), whether it is inside the added folders, whether
its name is one of the engine's temporary names, or whether it is a file at all.

**When it runs.** Whenever the journal is read with nobody mid-run: `recentRuns` (the app calls it at launch), and
before every apply, undo and Check Again. No Undo and no confirmation are involved.

**Shown** on `d6c82aa` and again on `a07ce18`, on the test-owned volume
(`forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch`): an ordinary one-step run, then that entry forged
to "started, cross-volume, no verified copy, the original is this file in the added folder (with its true
identity), the temporary copy is <a folder outside every added folder, with a file in it>". A new engine, the added
folders restored, one call to `recentRuns`. The step then reads "skipped: Interrupted while copying; the original
was not moved." and the never-added folder and its file are gone from their place, in the Trash.

**Severity: High.** The attacker is the one the threat model names (someone who can write the app's support
folder), as for SEC-048 and SEC-052, which were Medium because they also needed the user to choose Undo and a
victim whose identity matched. This needs neither: a launch is enough, and the target is any file or folder the app
can reach. It is not Critical: nothing is deleted or overwritten, the victim is in the Trash and can be put back.

**Fix (the chief's order of 09:30, all three required before recovery may trash anything).** The path is inside the
added folders as they are now, judged from the path alone; it is in the destination's own folder under one of the
engine's temporary names for this run and step; and its identity equals one recorded for this step before the copy
began. If any is missing: leave it where it is, say so in the step's message, never act on a folder, and when
recovery is reached from a plain read without grants, touch no user file at all. **Check:** the test above,
recorded as a known issue until then.

### SEC-052 A forged cross-volume entry gets a never-added file sent to the Trash — Medium (FIXED a07ce18, retested)
**Fix and retest (09:30 local, engine `a07ce18`).** Both cross-volume branches now ask containment of the copy's
recorded path before looking at it, the step is blocked as a whole when the copy is outside the added folders or
locked, and the added folders are asked again right before the Trash call. Retested: for the forged entry the
preview promises 0, undo restores 0 and says why, and the never-added file stays where it is. One thing to know
about the sentence undo shows ("... in a folder that is no longer added ... Add that folder again to undo it"): for
a forged entry that is the journal talking; if the user then adds that folder, the entry is inside the added
folders and undo will act on it. That is the trust the engine places in its own journal inside added folders, which
this review has not treated as a finding; I name it so the owner knows it is there. *As found:*
**Credit and cause.** Astra's independent read (08:48) saw that undo's cross-volume cleanup trashes the "verified
copy" without asking whether its folder is still added; Fable reproduced it as AS-028 (Medium): after a
cross-volume move, remove the destination folder from the sidebar, undo, and the copy is sent to the Trash from a
folder that is no longer added. I had read that code for SEC-048 and for the undo preview and did not see it. This
entry is the same gap from the side this review owns: the tampered journal.

**Shown** on `d6c82aa`, on the test-owned volume (`forgedCrossVolumeEntryCannotSendAnOutsideFileToTheTrash`): an
ordinary one-step run, then the journal entry forged to say "cross-volume, the original is still here, the copy is
<a file outside every added folder>", with that file's true identity as an attacker who can stat it would write
it. The preview promised 1 step; undo reported 1 restored; the never-added file was gone from its place, in the
Trash. `OperationUndoer.crossVolumeReversal` returns `.trashCopy` when the original is in place, and
`trashCopyIfOurs` checks only that the file at the recorded path has the recorded identity.

**Severity: Medium**, as SEC-048 was: it needs someone who can write the app's support folder and the user choosing
Undo, and then a file the user never added is moved, by this app, to the Trash. It is not deleted and can be put
back from the Trash, and nothing is overwritten.

**Fix.** The one the engine lead has written for AS-028 should close it: ask containment of the copy's recorded
path first in both cross-volume branches, and ask the current added folders again right before the Trash call.
**Check:** the test above, recorded as a known issue until that lands; then I remove the wrapper and retest.

### SEC-051 The undo preview promises what a lock or a read-only folder makes undo skip — Low (FIXED 64e523c + d6c82aa, retested)
**Fix and retest (08:25 local, engine `d6c82aa`).** The shared check now refuses, before promising: a lock or
append-only flag on the item or on either folder, no write access to either folder (which also covers a read-only
volume), a sticky folder that is not ours, a folder that changes parent without write access to itself, no read
access for a copy to another volume, and for a tag change a locked or unwritable file. What those calls cannot
settle reads as blocked. A step blocked this way is not carried forward, so a step that depends on it is blocked
too. For a restore out of the Trash the Trash folder itself is not asked (`d6c82aa`): inside the app sandbox it
might not answer as the system acts, and a refused restore is then skipped by undo with its reason, which is the
documented limit. Retested: the five cases now read "promised 0", and undo skips the same steps; the fuzzer with
locked items and read-only folders in its mix, three seeds of 300 cases: about 900 runs, 3,600 steps, 411 blocked,
0 over-promises, 0 careful-side misses; and the other side, because undo shares the check
(`whatIsReadOnlyButStillMovableIsPutBack`): a renamed or moved file made read-only, and a folder renamed in place
and made read-only, are still promised and restored. Whole suite on `d6c82aa`: 134 tests in 31 suites, all pass, no
known issue. **The chief's closing rule (08:10), which this review now follows:** the preview is a check at one
moment, not a guarantee (the contract in `API.swift` says so). A refusal the engine cannot see in advance (an access
list, system protection, a disk that goes away) is a documented limit, not a finding, as long as undo skips the
step and says why. What a Trash restore does inside the app sandbox was established live by the app lead, not by me (status board,
08:50): the sandboxed test app moved a probe file to the real Trash, the preview said 1 of 1 can be put back, undo
brought it back and nothing was left in the Trash, the same before and after `d6c82aa`.

*As found:*
**What.** The check that undo and its preview share (`OperationUndoer.reversal`, `Mover.preflight`) asks where the
item is, whether it is the same item, whether the place it goes back to is inside the added folders and free. It
does not ask whether those places may be changed. So the preview lists a step as able to be put back, and undo,
at the same moment, fails at the system call and skips it.

**Shown** on `de02c94` (`UndoPreviewFuzzTests.lockedOrReadOnlyPlacesAreNotPromised`), each after an ordinary run:
a renamed file with Finder's Locked box set (`uchg`): promised, then "Moving b.txt failed: Operation not
permitted"; the folder now holding a moved file made read-only: promised, then "Permission denied"; the folder the
file came from made read-only: the same; a tagged file made read-only: promised, then "Tags could not be changed:
Permission denied"; and two dependent steps (a tagged file inside a renamed folder, the folder locked): both
promised, both skipped, the second because the first never happened. Five cases, six promised steps, none restored.

**Severity: Low.** Nothing is lost or moved wrongly: undo skips the step, says why, and leaves the file where the
run put it. But the confirmation says "N of N changes can be put back" and that is not true, on the side the chief
ruled out (the preview may be more careful than undo, never less). A locked file or a read-only folder is ordinary.

**Fix (the engine lead's choice).** In the shared check, before promising: the item's and both parent folders'
flags (`UF_IMMUTABLE`, `SF_IMMUTABLE`, append-only), write access to both parent folders (`faccessat` with
`W_OK`, which also answers for a read-only volume), write access to the file for a tag change. It cannot be made
exact (access lists, system protection), so anything the check cannot settle should read as blocked, and a carried
step that depends on such a step is blocked with it. **Check:** the test above, recorded as a known issue until then.

### SEC-050 Undo and its preview look before they ask "is this inside?" — Info (FIXED 76c2a8d, retested)
**Fix and retest (07:55 local).** `reversal(of:gate:)` now asks containment of every recorded path first, from the
path alone (canonical parent, last name byte-wise, the Trash exception decided from the path too), before anything
looks at the item. Retested on `de02c94`: the forged outside entry gets "It is outside the folders you added."
whether the outside file exists or not. *As found:*
**What.** The per-entry check that undo and the new undo preview share (`OperationUndoer.reversal(of:gate:)`,
bfe4f63) first looks for the item at the path the journal records (`located`, an `lstat`; for a tag, a `realpath`),
and only then, inside `Mover.preflight`, asks whether that path is inside the added folders. The order was already
this way in undo; the preview makes the answer visible before anything is done.

**Shown.** A journal entry forged to point at a path outside every added folder (the tamperer of the threat
model: someone who can write the app's support folder) is blocked either way, and nothing is changed. But the
sentence differs: "... is outside the added folders or protected; it was left alone." when the outside file exists,
and "It is no longer at ..." when it does not (`aForgedJournalEntryOutsideTheFoldersIsNeverPreviewedAsUndoable`).
So the engine stats a path of the journal's choosing outside the added folders, and its answer says whether
something is there.

**Severity: Info.** No file is touched and no undo happens. The answer goes to the user's screen only: neither
undo nor the preview writes the reason back to the journal, so the tamperer cannot read it. It is a rule broken
rather than a harm done: nothing outside the added folders should be looked at on the journal's say-so.

**Fix (small).** In `reversal(of:gate:)`, ask the containment question on the recorded path first (byte-wise, on the
canonical parent, with the Trash exception undo already has) and answer "outside the folders you added" before any
`lstat` or `realpath`. **Check:** the last expectation of the test above, recorded as a known issue until then.

### SEC-049 Previews that are never applied stay in memory — Low (FIXED ebf62ef, retested; found in Phase D)
**Fix and retest (04:20 local).** The registry now keeps a fingerprint per issued item (the first 128 bits of a
SHA-256 over the item's id, rule id, operation, blockers and source snapshot, every field length-prefixed) plus its
issued position, never the items. Apply recomputes the fingerprint of each item it is handed. Previews older than
24 hours are dropped when the next one is issued, and all waiting previews together may hold 400,000 fingerprints
(about 40 MB); the newest preview is never evicted. Retested on `ebf62ef`: the same 24 abandoned previews of 2,000
files now add 4.8 MB (203 KB each, was 2.3 MB each). Because apply now acts on the handed item, the fingerprint is
the authority, so I wrote `PlanAuthorityFieldTests` before the fix and ran it on both engines: a subset of a preview
is applied in issued order and the rest cannot be applied later; 23 edits (new name, source, kind, tag, rule id, an
added warning, the snapshot removed, swapped or changed, the item id, a repeated item, an item from another preview,
another preview's id, and a destination that differs in one character at nine places along a 205-byte name) are each
refused with the tree untouched; a blocker cannot be removed, swapped for a warning, re-aimed or reordered; the run
is named from the engine's record. By reading, not by a test of mine: the 24-hour age uses the time the engine
recorded when it issued the preview, never the handed plan's date; the cap and the "newest is kept" rule are covered
by the engine lead's own registry test. Two notes, neither a finding: the rule's display name is not part of the
fingerprint (the applier never uses it), and once waiting previews exceed the cap, a newer preview evicts an older
one that may still be on screen (only for folders above 200,000 files; the apply is then refused, nothing is changed).
My first advice for this fix ("one digest per preview") was wrong, because a subset must stay applicable; I corrected
it on the status board before the fix was written.

**Adversarial review of the fix (06:05 local, `PlanSealAdversarialTests`, 3 tests, all pass).** Apply now acts on the
item it is handed, so I looked for a handed item that keeps an issued fingerprint and points somewhere else. The
fingerprint covers `URL.absoluteString`; the engine acts on `URL.path`; a URL holds more than its absolute string (a
base and a relative part). (1) `equalAbsoluteStringMeansEqualPath`: for seven names (a space, a percent sign, `#` and
`?`, a semicolon, a precomposed and a decomposed accent) every other way I could build the same absolute address
(from its string, as a file path or a string relative to each parent folder, relative to a base that ends in a file
name) gives the same `path` and the same engine path. (2) `sameAddressBuiltAnotherWayCannotRedirectAnApply`: every
such rebuilt source and destination handed to a real apply is either refused or does exactly the issued rename, with
a decoy file untouched. (3) `registryBookkeepingMatchesItsRulesUnderRandomUse`: 3,000 random steps of issuing
(sometimes larger than the whole budget), applying, and retrying used, evicted and unknown previews against a
registry of 6 previews and 1,000 fingerprints; after every step the count it holds equals what its rules say, a
waiting preview is accepted once, and nothing used or evicted is accepted again (seed printed on failure). Also read
for it and found sound: every string is length-prefixed and the issue count is hashed, so two different issue
lists cannot encode to the same bytes; names are hashed as bytes, so two spellings that Swift calls equal are
different items; the eviction loop cannot spin (an id is removed from the order list whenever its entry is). I found
no way through. What I did not try: a deliberate collision search on 128 bits, which is not a practical attack.

*As found:*
**What.** `PlanRegistry` (`Sources/SquaredAwayCore/RulePlanner.swift:223`) keeps every preview the engine issued, with
the operation and source snapshot of every file, so that apply accepts only what was issued. An entry leaves only by
being applied, or after 4,096 newer previews (`capacity`, raised for O9 so that background re-plans cannot evict the
preview on screen; the comment there says "entries are small", and they are not: an entry is the whole item list).
There is no way to discard a preview, and the 24-hour age limit is only checked when a preview is applied.

**Who makes abandoned previews.** Ordinary use. The app plans again every time it comes back to the front with a
preview open (`AppModel.revalidatePreview`, `Sources/SquaredAwayFiles/Model/AppModel.swift:565`) and keeps the fresh
plan; the old one stays in the registry. Refresh Preview does the same, and so does closing a preview without applying.

**Measured** (live heap after each preview is dropped by its caller; engine `7079c2d`, which is `eb01a07` for the
engine sources). In its own process, 24 abandoned previews of 2,000 files: 5.4 -> 59.6 MB, 2.3 MB per preview
(`AbandonedPreviewTests.previewsThatAreNeverAppliedDoNotPileUp`). In a scratch probe at 20,000 files: +23.2, +24.2,
+23.9, +24.1, +24.3 MB for five previews in a row, so about 1.2 KB per file per preview and no levelling. That is
about 120 MB for each abandoned preview of a 100,000-file folder.

**Severity: Low**, by the scale used for SEC-045 and SEC-041: availability only. No file is touched or put at risk,
nothing leaves the root, and relaunching the app clears it; if the app is killed for memory mid-apply, crash recovery
is the path already proven by the SIGKILL tests. It is the fastest-growing of the Lows and it is reached without any
attacker: fifty previews while tuning rules on a 20,000-file folder is over 1 GB.

**Fix options (the engine lead's choice).** (a) Keep a digest per issued preview instead of its items: apply
recomputes the digest of the plan it is handed, so single use and "only what was issued" still hold at about 100
bytes per preview. (b) Let the app say a preview is replaced or closed (`discard(id)`, or a `replacing:` argument to
`plan`), and call it from `revalidatePreview`, `refreshPreview` and the sheet's cancel. (c) Bound the registry by
items held, not by preview count. With (b) or (c) the O9 case still has to hold: the preview on screen must stay
applicable. **Check:** `AbandonedPreviewTests` (24 abandoned previews may add at most 16 MB; 53 MB as found, 4.8 MB after the
fix). Requirement: SR-G5.

### SEC-046 `FileOps` accepts names that are not one component — Low (FIXED 711c28f, retested)
**Retest:** `FileOpsNameGuardTests` (10 cases: `../x`, `../<mark>x`, `sub/x`, `..`, `.`, empty, and three source
names) all refused with the tree unchanged. `requireOneComponent` guards `renameExclusive`, folder creation and
identity lookups; handle-to-handle renames also pass `RENAME_RESOLVE_BENEATH`, retried without it only on `EINVAL`
(a macOS that does not know the flag), which is safe because the names are already single components.
As found:
SEC-044 was fixed where it started (path arithmetic, 2377c23), but the layer that makes the syscalls still trusts
its callers completely. Called directly, `FileOps.renameExclusive(folder, "a.txt", folder, "../escaped")` moves the
file out of the folder, and a source name of `../a.txt` pulls an outside file in
(`FileOpsNameGuardTests`, red at 0fd1372). No caller passes such a name today: the proofs, 3,200 fuzzed plans and
300 fuzzed applies found none. It is Low because it needs a second bug above it, and that is exactly what happened
once tonight. **Fix (SR-B5):** in `renameExclusive`, `openOrCreateFolder` (before `mkdirat` / `openat`) and
`identity(in:_:)`, refuse any name that is empty, `.`, `..` or contains byte 0x2F; optionally add
`RENAME_RESOLVE_BENEATH` / `O_RESOLVE_BENEATH` where the running macOS accepts them.

### SEC-044 Root escape through a dot-dot hidden behind a combining mark — High (FIXED 2377c23, retested)
**Retest at 2377c23 (01:25 local, inside the jail, AddressSanitizer build):** all four `HiddenDotDotTests` and all
four `CombiningMarkEngineTests` pass for every character; `pathContainmentIsByteWise` passes; the plan fuzzer passes
with the seed that found the escape (14130619291868983016) and with eight more seeds at 400 cases each (3,200 plans);
a new apply-side fuzzer (`fuzzApplyNeverChangesAnythingOutsideTheRoot`: hostile templates through rules and manual
operations, then a byte-level check that nothing outside the root changed) passes 300 cases, and the same seed (11)
catches two escapes when run against the engine before the fix (b5a4576), so the test is not vacuous. The fix makes
every split, parent, last-component, inside and prefix test work on UTF-8 bytes and adds `NameRules.looksLikeDots`.
Still to verify: the app's own rename validation (`Model/AppModel.swift`, sonnet). Follow-up hardening: SEC-046.
What follows is the finding as confirmed before the fix.

High: a file was moved out of the granted folder, and folders were created outside it, on the committed engine,
with an unblocked preview. That breaks invariant 8 and the app's basic promise. The rule-set variant needs only an
imported rule set. Not Critical: one level above the root only, nothing is overwritten (`RENAME_EXCL`) or deleted,
the move is journaled, and a sandboxed build would be stopped by the kernel sandbox. CWE-22 / CWE-176.
- **Where:** `Sources/SquaredAwayCore/Paths.swift`: `components` (`path.split(separator: "/")`), `parent` and
  `lastComponent` (`lastIndex(of: "/")`) work on Characters. In `root/../\u{0301}x` the second slash and the accent
  are one Character, so Swift sees the single component `../́x` and no `..`. `standardized` therefore leaves the
  `..` in place, `parent` returns `root`, `lastComponent` returns `../́x`, and the grant check (a byte prefix test)
  passes because the string still starts with `root/`. `FileOps` then hands `../́x` to `renameatx_np` / `mkdirat`
  relative to the root's descriptor, and the kernel, which splits on bytes, steps out of the root.
  The same blind spot is in every "does this name contain a slash" test: `Template.swift` (rename templates),
  `NameRules.validNewName`, and the app's rename validation.
- **Proof** (`HiddenDotDotTests`, all red at d5bac42, 4 combining characters each; everything stays inside the
  test fixture, whose base folder plays the part of the root's parent):
  - `renameCannotLeaveTheRootThroughAHiddenDotDot`: `plan(manual: rename a.txt -> root/../<mark>x)` is not blocked;
    apply moves the file to `<parent of root>/<mark>x`.
  - `moveCannotCreateAnythingOutsideTheRoot`: a manual move to `root/../<mark>x/a.txt` creates the folder
    `<parent of root>/<mark>x` (the file itself is then refused).
  - `ruleTemplateCannotCreateAnythingOutsideTheRoot`: a rule with move template `../<mark>x` does the same. With
    `~/Downloads` as the root that is a new folder in the home folder, which invariant 8 says can never be a destination.
  - `pathArithmeticSplitsOnBytes`: `standardized("/a/b/../<mark>x")` keeps the live `..`; `parent("/a/b/<mark>x")`
    is `/a`.
  - The plan fuzzer finds it since its templates include these characters (seed 14130619291868983016, through
    U+0600, a "prepend" character that fuses with the slash AFTER it).
  - Kernel probe: `renameatx_np(fd, "a", fd, "../<mark>x", RENAME_EXCL | RENAME_NOFOLLOW_ANY)` succeeds and escapes;
    with `RENAME_RESOLVE_BENEATH` added it fails with errno 107 and honest names still work.
  - Damage control, tested: `anEscapedRenameCanAtLeastBeUndone`: the escaped move is in the journal and undo
    brings the file back to its place (restored 1, skipped none).
- **Fix:** (1) split paths on bytes everywhere (`utf8.split` on 0x2F, `utf8.lastIndex(of: 0x2F)`), and test for a
  slash on bytes; (2) in `FileOps`, before every `renameatx_np`, `mkdirat`, `openat` and `fstatat` relative to a
  folder descriptor, require the name to be exactly one component (no 0x2F byte, not `.` or `..`) and fail closed:
  this alone stops all three proofs; (3) add `RENAME_RESOLVE_BENEATH` / `O_RESOLVE_BENEATH` as a kernel backstop
  where the running macOS accepts them (present in this SDK; check macOS 14; `mkdirat` has no such flag).
  Requirements: SR-B1 amended, SR-B5 added.
- **Every Character-based separator or prefix test at 9d2a423** (so the fix is complete in one pass):
  - Decides safety, must change: `Paths.swift:17,26,31,37,63,92-93`; `SafetyGate.swift:30` (`spelled.split(separator: "/")`);
    `ProtectedPaths.swift:91-92` and `RulePlanner.swift:135` (new in 38cafdc: `hasPrefix`, `lastIndex(of: "/")`);
    `Template.swift:29` (rename template slash check), `:131` (`NameRules.validNewName`), `:139` (`validFolder`);
    `RulePlanner.swift:115-116` (absolute and `~/` detection).
  - Wrong but harmless today, fix for consistency: `Template.swift:31,133` (the "would hide the file" rule misses
    `.` + combining mark, so a rule can produce a hidden name), `IgnoreList.swift:20`, `ItemInfo.swift:92,113`,
    `RuleValidator.swift:109,157`.
  - App (sonnet): `Model/AppModel.swift:435` (inline rename accepts `../<mark>x`, the user-typed path to proof (a)),
    `Model/RuleDrafts.swift:158`, `Tree/TreeController.swift:233-234,350` (UI only).
  - Not affected: NUL checks (`contains("\u{0}")`): a control character never fuses with its neighbors.

### SEC-040 "Inside" checks are grapheme-based — Medium (FIXED 2377c23, retested with SEC-044)
Medium: the single function behind every "is this path inside that folder" decision gives the wrong answer for a
whole class of names an attacker can choose, and that switches off the protected-path guard (invariant 8) for those
names. Not High because no write into a protected place was demonstrated: the separate, byte-exact grant check still
contains every change, and no protected tree sits inside a folder that can be granted. CWE-176 / CWE-22.
- **Where:** `Sources/SquaredAwayCore/Paths.swift:61`, `Paths.isInside`: `return p.hasPrefix(f + "/")`. Swift compares
  Strings by extended grapheme cluster. A name that STARTS with a combining character (U+0301 accent, U+1A18
  Buginese vowel sign, U+20DD enclosing circle, U+FE0F variation selector, U+200D zero-width joiner) fuses with the
  `/` before it into one Character, so `"/a/b/\u{0301}x".hasPrefix("/a/b/")` is false. APFS accepts such names
  (`apfsAcceptsNamesThatStartWithCombiningMarks`).
- **Proof (all fail at 9e290eb):** `CombiningMarkEngineTests`:
  - `pathsIsInsideSeesNamesThatStartWithCombiningMarks`: `isInside` false for all six names.
  - `protectedTreesCoverNamesThatStartWithCombiningMarks`: `isProtectedItem`, `isProtectedDropFolder` and
    `isProtectedDestination` say `/System/<mark>x`, `/Library/<mark>x`, `/usr/<mark>x`, `/Applications/<mark>x`,
    `~/Library/<mark>x` are NOT protected (pure string checks; nothing was touched).
  - `folderCannotMoveIntoItsOwnDescendant`: moving `album` into `album/<mark>x/album` is not flagged in the preview;
    apply then creates the stray empty folder `album/<mark>x` (the kernel refuses the rename itself, contents intact).
  - `destinationInsideAFolderAnotherItemRemovesIsBlocked`: a destination inside a folder the same plan renames away
    is not blocked, so the preview no longer shows what apply does.
  - Tripwire: `SourceSurfaceTests.pathContainmentIsByteWise`.
- **Also affected** (by reading): iCloud Drive detection in `ItemInfo.swift` (`isInside(path, iCloudDrive)`), and a
  folder directly inside a protected tree with such a name would be accepted as a root (`RootAccess.acceptableFolder`
  calls `isProtectedDropFolder`; not tested end to end because that needs a real folder inside `~/Library`).
- **How it was found:** the plan fuzzer (seed 12822726532331336774) generated a file named U+1A18…; this suite's own
  containment helper had the same bug and reported an "escape" that was not one.
- **Fix:** `key(path).utf8.starts(with: (f + "/").utf8)`. No `hasPrefix` / `hasSuffix` on paths anywhere (SR-B1).

### SEC-041 Regex budget is wall-clock — Low (FIXED 4eb7b42, retested)
**Retest:** the budgets now count the matching thread's CPU time (`CLOCK_THREAD_CPUTIME_ID`).
`regexTotalTimeIsBoundedAcrossManyNames` stops at the 2 s plan budget (2.05 s) instead of being refused early;
the four catastrophic patterns are still refused in about 0.1 s. As found:
The 10 ms per-name and 2 s per-plan limits (338d0ac) are measured with `Date()`. On a loaded machine a match that
normally takes 3 ms can exceed 10 ms, and the whole preview is refused with "took too long". Observed tonight: the
same 1,000 names were planned until the 2 s budget in a quiet run (refused at 2.04 s, correct) and refused after
0.60 s while other suites were running. Fail-safe and retry works, but a legitimate rule can fail at random.
- **Fix:** count work instead of time: `NSRegularExpression` calls the `.reportProgress` block at a steady rate of
  matching steps, so a limit on callbacks per match and per plan is deterministic. Or use thread CPU time
  (`clock_gettime(CLOCK_THREAD_CPUTIME_ID)`). **Check:** `regexTotalTimeIsBoundedAcrossManyNames` prints the timing.

### SEC-045 The operation log grows without bound — Low (FIXED 9cb5950, retested)
**Retest:** `RetentionTests.oldRunsArePrunedButNeverTheNewest200OrAnUncertainOne`: 206 runs backdated by 100
days; after the next run in a fresh process exactly the 4 prunable old runs are gone, the newest 200 stay, a run
marked `needsRecovery` and a run with an unsettled entry stay, no orphaned entries, integrity check ok, the WAL is
small, the files those old runs moved are untouched, and a kept run can still be undone. The policy (90 days, at
least 200 runs) is the chief's; it means undo history older than that is forgotten, which the owner should know.
As found:
Nothing in `Sources/SquaredAwayCore` deletes old runs, checkpoints the WAL on purpose or caps its size (no `DELETE FROM`,
`VACUUM`, `wal_checkpoint` or `journal_size_limit` anywhere). Measured in the soak: 25 MB in the support folder after
two runs of 20,000 items each, and 51 MB after four (about 640 bytes per item per run, WAL included): growth is
linear and never reclaimed. It does not slow the engine down at this size: in the four-cycle soak the fourth undo
(21.9 s) was the fastest. Impact is disk use over months, not safety.
**Fix:** keep the last N runs or N days (undo only ever needs recent ones), delete older runs in one
transaction at engine start, set `PRAGMA journal_size_limit`, and run `PRAGMA wal_checkpoint(TRUNCATE)` after each
finished run. **Check:** `SoakTests.repeatedCyclesStayFlat` (prints sizes and timings), `logGrowthIsMeasured`.

### SEC-048 Undo trusts the journal for where its files come from — Medium (FIXED 99873c7, retested)
**Retest at 694889c (02:14 local, inside the jail):** `forgedEntryCannotPullAnOutsideFileIntoARoot` now reports
`restored 0` with the reason "outside the added folders or protected; it was left alone", and the new
`forgedTrashEntryCannotPullAnOutsideFileIntoARoot` (the forged record claims to be a Trash restore) reports
`restored 0` with "is not in the Trash; it was left alone". The never-granted file stays where it was in both. Every
move now has a source rule: a granted, unprotected source for moves, renames and cross-volume copies, or a source
directly inside the item's own volume Trash for Trash restores. The full suite still passes (116 tests in 25
suites), so honest undo, Trash restore and cross-volume undo are unaffected. As found:
Medium: it needs someone who can write the app's support folder (another process of the same user) and the user to
click Undo, but then the app moves a file it was never allowed to touch, including from a protected location,
which invariant 8 forbids. With the broad access this kind of app is usually given (Full Disk Access, or a folder
permission), that makes it a confused deputy for a process that has no such access itself. Nothing is overwritten
or deleted, and the move is journaled. CWE-441 / CWE-345.
- **Where:** `Sources/SquaredAwayCore/OperationUndoer.swift:90, 99, 122, 132`: every undo move calls
  `mover.move(from:to:expected:checkSource: false)`. With `checkSource` false the source is checked only against the
  identity stored in the journal, never against the granted roots or the protected paths; only the destination is.
- **Proof** (`TamperedJournalTests.forgedEntryCannotPullAnOutsideFileIntoARoot`, red at 5cac8ca, all inside the
  fixture): after one honest run, the test rewrites that run's entry in the fixture's own journal so that its
  destination is a file in a folder that was never granted, with that file's true device and inode, and its origin
  is a new name inside the root. A fresh engine's `undo` reports `restored 1` and the never-granted file is now
  inside the root.
- **Not shown:** that an attacker without access to a file can learn its inode (the forged record needs it); and no
  real protected path was used.
- **Fix:** in undo, the place a file is taken FROM must pass the same checks as in apply: inside a currently granted
  root and not protected, with one exception, the Trash folder of the item's own volume, and only for entries whose
  kind says the engine put the item there (`trash`, or the original of a cross-volume move). Everything else is
  skipped with a reason. Optional later: authenticate journal rows (a key in the Keychain) so tampering is detected
  rather than contained.

### SEC-047 The sandbox test shares the real app's data — Low (FIXED 5cac8ca, by reading)
**Review of the fix (02:08 local, read, not run):** the test variant is now a different app
(`SquaredAway Files Sandbox Test.app`, executable `SquaredAwayFilesSandboxTest`, bundle id
`dev.camozeroday.squaredawayfiles.sandboxtest`), so it has its own container; the script kills only that executable
(`pkill -x`); the `~/Documents` and `~/Desktop` probes are gone. One nit, safe in the right direction: the cleanup
at `scripts/sandbox-test.sh:32` still compares the container path with the OLD bundle id, so it never removes the
test container's `Data` and later runs start from leftover state. As found:
`scripts/sandbox-test.sh` (4c08bef) builds a sandboxed DEBUG bundle with the real bundle id, so it runs in the real
app's container (`~/Library/Containers/dev.camozeroday.squaredawayfiles`). It removes `Data` afterwards only if the
container was empty before. Once the owner has used the sandboxed app, a test run adds its temporary folder to the
owner's real roots list and its apply and undo runs to the owner's real journal, and leaves them there. It also
starts with `pkill -f "SquaredAway Files.app/Contents/MacOS"`, which kills any running copy of the app, the owner's
included. And it probes `~/Documents` and `~/Desktop` (read attempts that the sandbox should refuse): tests are not
supposed to touch real user folders at all. Not run by me; this is from reading the script.
**Fix:** give the `--sandbox-debug` bundle its own bundle id (for example `…squaredawayfiles.sandboxtest`) so it
gets its own container, which the script may then create and remove freely; kill only the process it launched;
drop the two real-folder probes (the never-granted temp folder already proves the point).

### SEC-042 Trash is detect-after — Low (residual, ACCEPTED by the owner in writing 2026-12-15)
`FileManager.trashItem` only takes a path. The engine opens the parent folder without following links, checks the
item's identity, trashes by canonical path, then checks that what landed in the Trash is the same item, and marks the
entry `needsRecovery` if not (8cb4229, SR-C4). A local process that swaps the parent in the window between the check
and `trashItem` gets a different item moved to the Trash: recoverable, flagged, never undone automatically, never
deleted. There is no public API that trashes by file descriptor, so this cannot be closed, only narrowed.

### SEC-043 Hard-linked files share tags — Info (residual, ACCEPTED by the owner in writing 2026-12-15)
Finder tags live on the inode. If a file in a granted root is a hard link to a file elsewhere on the same volume,
"Add tag" also tags that other name (`PlatformHazardTests.hardLinkTagsAreShared`). Moves and Trash affect only the
name inside the root. Option: warn in the preview when `st_nlink > 1`.

## Fixed findings: what was retested

All retests ran inside the write jail against committed code (commit in the Status table).
- **SEC-008** `ExhaustionTests.sparseFilesDoNotOverflowSummaries`: 600 x 16 PiB sparse files, summary returns
  (pass 1: SIGTRAP, exit 133).
- **SEC-001** `ConcurrencyTests.destinationCreatedDuringApplyIsNeverReplaced` (400 races, 0 losses),
  `SourceSurfaceTests.engineUsesNoReplacePrimitives`. Platform proof stays in `PlatformHazardTests`: `moveItem`
  replaced a racing file in 2,902 of 3,000 tries, `renamex_np(RENAME_EXCL)` in 0.
- **SEC-007** `intermediateDirectorySwappedForSymlink` (tag, rename, move, trash), `sourceSwappedForSymlinkAfterPlanIsNotFollowed`
  (3), `rootSwappedForSymlinkAfterGrant`, `symlinkedFileAddTagLeavesTargetUntouched`, `OwnedTrashTests.symlinkedFileTrashMovesLinkOnly`.
  Source: `O_NOFOLLOW_ANY` / `RENAME_NOFOLLOW_ANY` on every mutating call, tags through an fd on the item.
- **SEC-002** `sourceReplacedByDifferentFileAfterPlanIsSkipped`.
- **SEC-021 / SEC-025** `CrashHarnessTests`: SIGKILL mid-apply (12 kills over 300 files), mid-undo (12), mid
  case-only rename (6): every file in exactly one place, log matches disk, undo restores, an interrupted undo resumes.
- **SEC-020 / SEC-022** `LogDurabilityTests` (9 tests): 0700 / 0600, WAL, versioned, corrupt / truncated / garbage
  pages never allow an unlogged change and the damaged file is kept, read-only and locked logs block changes, a
  future schema is refused, SQL-metacharacter paths round-trip byte for byte. `fullfsync` and `checkpoint_fullfsync`
  are set (read in source; power loss itself cannot be tested here).
- **SEC-023** `CrossVolumeTests` (4) on real disk images: copy, verify, trash the original, undo; disk full; read-only
  destination; destination detached during the move. New `CrossVolumeKillTests`: SIGKILL at random points of a
  192 MB cross-volume move, 6 kills (4 with the source still in place and no destination file, 2 with the move
  complete): original always intact in place or in the Trash at the recorded path, never a partial final name, undo
  restores, no `.arbor-partial` files left.
- **SEC-009** `regexBacktrackingIsBounded` (4 patterns refused in about 0.1 s), `regexTotalTimeIsBoundedAcrossManyNames`
  (1,000 names x 3 ms: refused at 2.04 s).
- **SEC-035** `releaseBuildIsNotTestable`. **SEC-036** `entitlementsAreMinimal` (now reads a real file: exactly the
  three keys), `bundleScriptDeclaresNoRemoteSurface`.
- **App (Sonnet)**: a release build of HEAD has 0 strings for `SQUAREDAWAY_DEMO`, `SQUAREDAWAY_MOCK`, `SQUAREDAWAY_SNAPSHOT_DIR`,
  `SQUAREDAWAY_SUPPORT_DIR`, `DemoDriver`, `MockEngine`, `MockFileSystem`, `StubDraggingInfo`, `URLSession`, `NWConnection`;
  no network framework linked. The only environment reads left are inside `#if DEBUG`.

## Checked and found clean
- **`52dc132` (C2 / AS-057), read 2026-11-29 05:15, against the table of answers.** `FileOps.look` has four
  answers and six call sites. After this commit both definite answers (absent, present) are given only when
  `stillLeadsToHeld` holds: the recorded parent, opened again the same way, is the held folder by volume and
  inode with the same names missing below it. Away and unknown only ever refuse or keep a step open. So no call
  site can turn a look through a displaced folder into "gone", "not there", or "is at this path". No new place
  where anything is changed; no new open of an item; no new direct comparison of numbers (the confirmation goes
  through `isSameItem`); the seam is unchanged. Limit, named by all three readers: a swap AFTER the confirmation
  is not seen. Not checked by me: that the 13 new core cases fail on the old code (the engine lead's run).
- **`95e9f3d` (C1 / AS-055), read 2026-11-29 00:30 to 00:50, from the security seat.** `FileOps.look` and its six
  call sites (undo's preview and its action, the settling of an interrupted undo, the settling of a move stopped
  after its verified copy, and two in the recovery sheet, which still asks "is this place inside the added
  folders" before it looks, SR-I6). It changes nothing: it opens folders the way every action does (canonical
  spelling, no link followed, walking up only past a missing folder), asks ONE name through the held folder
  without following, and never opens the item. "Present" carries the held folder's UUID and only on that folder's
  mount; "absent" needs the recorded path to lead to the same folder again. What a journal forger gains from it:
  nothing new. A forged row could already make launch look at a path it names (the settling has always read
  identities at journaled paths) and can write "undone" itself; the look adds an error text to a step's message,
  no change to any file. The seam `lookSeam` is the one thing here that could turn "unknown" into "gone", and
  only if something set it: `theTestSeamsInTheChokePointAreNeverSetByShippedCode` holds that nothing under
  `Sources/` does. Not checked by me: the wording of the new sentences in the window; behaviour on a real failing
  disk (the I/O error is only injected, in the engine lead's tests).
  **NOT CLEAN AFTER ALL (05:05): the second vendor's C2.** The sentence above about "absent" is true and is half
  of what needed checking: a "present, different item" answer is also taken as "gone" by undo and recovery, and
  that answer is not checked against the recorded path. See the verdict at the top and "Mistakes of mine".
- **No network, no process, no script surface** (source tripwires over all of `Sources/`; release binary links and
  symbols). One reviewed exception since Phase D (fadf6e2, 6b6a93a): the "Open Privacy Settings" button calls
  `NSWorkspace.shared.open` once. `SourceSurfaceTests.privacySettingsLinksAreFixedSystemAddresses` allows exactly
  that line and fails if the call appears anywhere else, leaves the private `PrivacySettings` enum, or can be given
  anything but one of its fixed `x-apple.systempreferences:` literals (no interpolation, no file or web address). No deletion or truncation API outside the engine's own support files (tripwire, with the exempt files
  listed and reviewed in `SourceSurfaceTests.swift`).
- **Undo preview** (`bfe4f63`, read adversarially at 07:35; `UndoPreviewAdversarialTests`, 5 tests). It cannot be
  made to lie by the caller: a run handed in with an extra entry, paths swapped to a never-added file and outcomes
  flipped still previews the stored run, in undo order, with none of the caller's paths, and the number it calls
  restorable is what undo then restores. A run id the journal never held promises nothing. It takes no lock: with
  the run lease held elsewhere (shown by an apply being refused as busy) it answers at once, and the lease is free
  afterwards. It is read-only: previewing an unfinished run changes no journal row (compared row by row through a
  read-only connection) and no user file, and the unproven step is listed as blocked. A forged journal entry that
  points outside the added folders is never previewed as undoable. Found there: SEC-050 (Info, since fixed). Undo
  itself was refactored onto the shared check in the same commit; the whole suite (SIGKILL harness, forged-journal
  tests, cross-volume undo) passes on it, and both sanitizers were clean on it (131 tests each, no reports).
  **Carry-forward (`de02c94`, AS-025), attacked at 07:55.** `UndoPreviewFuzzTests.thePreviewNeverPromisesMoreThanUndoDoes`
  builds random runs whose steps depend on each other (a file tagged or renamed inside a folder that a later step
  renames or moves, a file moved into a folder that is then renamed), disturbs the disk in half of them, and
  compares the preview with the real undo taken at the same moment. Before the change (bfe4f63): 119 runs, 468
  steps, 0 over-promises, 18 careful-side misses (AS-025). After it, three seeds of 300 cases: about 900 runs, 3,600
  steps, 0 over-promises and 0 careful-side misses. Read for it: the carried view compares paths byte for byte and
  treats a place that matches a changed one only under another spelling (case, Unicode form) as unknown, which
  blocks; a copy across volumes is unknown; a freed place is never promised. What the fuzzer did NOT cover at first, and
  where I then found SEC-051: places that may not be changed (locks, read-only folders); they are in its mix now.
  Still not covered by my fuzzer: runs on two volumes, the Trash (the safety suite has tests for both on disk
  images), and nested added folders.
- **Plan authority**: forged, edited and replayed plans are refused; grants come from current bookmarks and are
  re-read before each step; a removed root stops the next change (`removedRootIsNoLongerGranted`, Astra's suite).
  **Not as clean as I wrote (09:20):** that holds for every step that goes through the mover. It did not hold for
  the cleanup half of a cross-volume undo (AS-028, SEC-052), which trashed the copy without asking.
- **Journal-side sweep (chief 09:25): every journal field that leads to an action on a path, forged to point
  outside the added folders, then a launch-style read and an undo, on the test-owned volume.** Two findings:
  `temp_path` of an interrupted cross-volume step (SEC-053, High, open) and the cross-volume copy named by `to_path`
  (SEC-052, Medium, fixed). Clean on `a07ce18` (`everyOtherForgedJournalFieldLeavesOutsideFilesAlone`, plus the two
  SEC-048 tests): `to_path` of a move and of a Trash record; `from_path` as the place undo puts an item back;
  an `addTag` record on a file outside (its tag stays); `source_trash_path` naming a file that is in no Trash; a
  cross-volume record whose copy to bring back is outside; a `created_folders` row naming an empty folder outside;
  `temp_path` of an interrupted same-volume step. Read, not tested: a Trash record whose `from_path` is outside goes
  through the same first question as the tested move; the settling of an interrupted undo and the recovery report
  only read. Those reads (`lstat` of journal-named paths in `RecoveryReporting` and `Recovery.settle`, with no
  containment question first) are the SEC-050 kind: they act on nothing and their answer reaches only the user's
  screen. Outside this sweep and worth the owner knowing: the list of added folders is itself a file in the same
  support folder; in the sandboxed build its entries are bookmarks only this app can mint, in a build without the
  sandbox they are not, so there a tamperer who can forge the journal can also add a folder.
- **What an independent read found after me (astra 08:48, reproduced by fable 09:02), in code I had reviewed:**
  AS-026 (Low) the undo preview is not strictly read-only on an engine that has not opened its journal yet (it can
  create the journal, or set a damaged one aside); my own test compared journal rows on an existing, healthy
  journal and so could not see it. AS-027 (Low) a locked verified copy is promised and then not cleaned up.
  AS-028 (Medium) see SEC-052. AS-029 (Low) a dangling link copied back across volumes is refused by the new
  read-access question. All four are in `docs/SAFETY_AUDIT.md`; fixes are written and wait for the chief.
- **Fuzzing**: 150 random trees x templates per run: planning never wrote to disk (several runs, seeds printed).
  Containment held for every template WITHOUT separator-hiding characters; once the generator was given combining
  and prepend characters it found SEC-044 at once, so containment is NOT clean (see Open findings). Apply then undo
  restored names, bytes, xattrs, tags and mtimes in 40 random cases per run. 300 mutated rule set files per run
  never crashed import.
- **Protected paths**: 24 spellings (case, `/private`, `/etc`, firmlinks, `..`, trailing and double slashes) and
  symlinks into `/System`, `~/Library`, `/private/etc` are blocked; protected and too-broad folders are refused as
  roots (8 cases). Limited by SEC-040 and SEC-044.
- **Token and template traversal**: 14 rename and 9 move cases (stem `..`, NUL, `~`, percent-encoding, 400-byte
  expansions): blocked or contained. These cases use plain slashes and dots; the hidden-separator class is SEC-044.
- **Rule store and import**: hostile names never become paths (13 names), delete is confined, an import with a
  colliding ID does not replace a set, format is versioned and a future version refused, 64 MB and 200,000-deep JSON
  refused quickly, a FIFO named `.json` does not hang.
- **Exhaustion**: FIFO in the tree never opened, 1,500 nested folders (3x PATH_MAX) handled, extreme numbers refused
  without a trap, 5,000 tags and a 1 MB xattr do not slow the scan.
- **Concurrency**: two applies of one plan, two engines on one support directory, a second instance refused as busy,
  cancel mid-run returns the partial run and the log matches the disk.
- **One place changes a user's file, and a fence keeps it that way (`e90f3e5`, completed in `5f75484`).** Since the
  chief's decision of 09:55 every change to a user's file (Trash, rename, publish, the two-step case-only rename,
  creating a folder or a file, and the cross-volume copy) is made in `Sources/SquaredAwayCore/UserFiles.swift`,
  which reads the added folders inside the action and proves place, containment and identity as its last step
  before the system call. Whether that closes the class is a source judgement, and it is not mine: astra's read of
  `e90f3e5` said NOT closed and named the cases, the second reader bounded them at five (F1 to F5), and the
  acceptance read of `5f75484` (10:53) says closed. My part is that it stays closed. Four source tripwires, run with
  every pass of the suite, each first shown to catch sample breaches and to pass sample legitimate lines:
  - `userFilesAreChangedOnlyInTheChokePoint`: the raw calls (trashItem, the rename family, mkdir, createDirectory,
    the attribute writes, copyfile, fcopyfile) appear only in `UserFiles.swift` or on reviewed lines: six lines of
    the four primitives in `FileOps.swift`, two in `TagStore.swift`, and seven for the app's own files. Those four
    primitives are called only from `UserFiles.swift`. copyItem, clonefile, link, symlink and createFile appear
    nowhere. The copy's flags (`COPYFILE_EXCL | COPYFILE_NOFOLLOW`) and the exclusive, no-follow creation of the
    file a copy is written into are pinned as text, which until now was "checked by review" (SR-C5).
    On `5f75484`: "calls outside it: 0".
  - `filesAreOpenedForWritingOnlyOnReviewedLines`: outside the choke point a file is opened with a write flag on
    five reviewed lines only (the copy's target, the run lock, the journal file twice, a support-store temporary),
    each with a fixed set of write flags, so a later `O_TRUNC` or `O_CREAT` there fails; no FileHandle for writing,
    no `Data.write(to:)`, no fopen, no mkstemp anywhere in the engine. On `5f75484`: 0.
  - `ownFileHelpersAndPermissionChangesStayInTheSupportStores`: the support stores' helpers replace or delete at
    whatever path they are handed, so only the stores may call them; permissions and file flags are changed on four
    reviewed lines, all on the app's own files. On `5f75484`: 0.
  - `engineHasNoDeletionOrTruncation` now also refuses `COPYFILE_MOVE`, `COPYFILE_UNLINK` and `O_TRUNC`.
  **Two holes in this fence, found by the second reader's peer review at 13:37 and closed at 13:55; neither was
  breached (no such line existed).** (W1) Every call pattern refused anything written after a dot, so that
  `x.unlink(` would not be taken for the system call, and with that it also let `Darwin.unlink(path)` through, in
  every rail. That spelling is the only way to reach the system call from inside a type that has a method of the
  same name, and those types are the sensitive ones. Now the call patterns accept a system module in front, and
  `noCallIsDisguised` refuses outright, anywhere under Sources: a module-qualified call, a call through a
  backtick-quoted name, and a system function used as a value. (W2) The deletion rail and the no-replace rail
  skipped five files whole (the support stores and the journal), and a comment in the source could excuse its own
  line. The journal file now starts removals in the user's folders, so a deletion written there had to be seen.
  Now no file is exempt in any rail and no comment excuses anything: every excused line is listed in the test with
  its file, its text and how many lines of that file carry it, so a line that moved fails and a copy of a reviewed
  line pasted elsewhere in the same file fails too. That covers five deleting lines (each a file of the app's
  own), two rename lines in the support store's writer, fifteen calls to the support stores' own
  write-or-delete-at-a-path helpers, the calls to the two private copy helpers, and the reviewed sites of the
  general scans. A pattern that does not compile now fails the test instead of silently fencing nothing.
  Limits, stated plainly: these are scans of source text by name. They do not see a system call I did not list or
  a call reached through something I did not think of, they read the working tree unless run from a commit
  snapshot (my runner does the latter since 12:30), and a reviewed line that changes fails the test on purpose
  until someone looks at it again. One thing I had written wrongly in the first version of the fence: the
  support-store writers are not only for the app's support folder. `PrivateFiles.writeNew` also writes the one
  rule-set export, at the place the user names in a save panel, created new and never replacing
  (`RuleSetStore.swift:147`).
- **The choke-point engine under the suite and both sanitizers.** `1850f30` (10:45, committed sources, jailed):
  138 tests in 31 suites pass, no known issue; ThreadSanitizer 138, no reports; AddressSanitizer 138, no reports.
  `4af37b7` (09:55): ThreadSanitizer 138, no reports; AddressSanitizer no reports, 137 of 138, the one failure my
  own tripwire reading a declaration as a call (fixed `b00e67a`). `5f75484` (11:10): plain build, 139 tests in 31
  suites pass, 1 known issue (SEC-054). Sanitizers on `5f75484` (11:15, builds checked to be instrumented, the 15
  source scans left out because they do not execute engine code): ThreadSanitizer 126 tests in 30 suites, pass, no
  reports; AddressSanitizer 126 tests in 30 suites, pass, no reports. The suite has since grown to 143 tests.
- **`6b0791a` (11:40, committed sources, jailed):** plain build, 144 tests in 31 suites pass, no known issue; the
  four fences read 0, 0, 0 and "declared once, called once". Sanitizers on this commit (12:20 to 12:30, engine,
  tests and scanned sources all taken from the commit, builds checked to be instrumented): ThreadSanitizer 144
  tests in 31 suites, pass, no reports; AddressSanitizer 144, pass, no reports. The fourth full run of the release
  gate, by the data-integrity lead, was green on the same engine at 12:14.
- **A file name cannot become a link or formatting in the app's own text (probed 13:36, during the thaw after the
  fifth green).** The app puts names it does not control into text literals by interpolation in about twenty
  places: the file being worked on (`PlanSheet.swift:183`), folder names (`ContentView.swift:191`,
  `SidebarView.swift:64`), rule-set names, which can come from an imported file (`ContentView.swift:104`,
  `UndoSheet.swift:47`), paths and reasons (`ContentView.swift:77`, `:135`). A SwiftUI text literal is a localized
  key in which Markdown is rendered, and no place uses `Text(verbatim:)`, so the question was whether Markdown
  inside an interpolated VALUE is rendered too. I did not know and did not guess. A scratch program outside the
  repo decided it by laid-out width, no window, no network: for the value `[Click](https://example.invalid/...)`,
  `Text(verbatim:)` is 351 points wide, `Text(LocalizedStringKey(value))` is 30 (the rendered link, the control
  that proves the method sees Markdown), and `Text("\(value)")` is 351; `Text("Doing \(value)")` and a `Label` with
  the value are the literal length too. The same with bold and italic marks (195 literal, 158 rendered, 195
  interpolated). So the name is shown as written. Kept that way by `appTextNeverTurnsDataIntoMarkdownOrLinks`: no
  `LocalizedStringKey(...)`, no `Text(.init(...))`, no attributed text from Markdown or HTML except one reviewed
  line, no `Link`, no `openURL`, anywhere under Sources. The one reviewed line renders the bundled `ATTRIBUTION.md`
  (`SettingsView.swift:115`); the same test requires that file to contain no link (it has none: 11 lines).
- **`0d432c9` and the fifth full run of the release gate.** Plain suite 146 tests in 31 suites, pass, no known
  issue (13:00). The data-integrity lead's fifth full run of the gate was green on that engine at 13:30, the
  security suite inside it 146 of 146. Sanitizers were last run on `8017bf8` (clean, 146 tests each); `0d432c9`
  differs from it in one reporting file.
- **`85fd7ee` (20:10; AS-051 and AS-052 identity by volume UUID and inode, AS-053 link attributes both ways,
  AS-054 the volume asked inside the choke point).** Whole suite on that engine, jailed: plain 161 tests in 31
  suites, pass, no known issue (tests then committed unchanged as `b11c711`; a first run, before the fences were
  re-pinned, failed only on five fences that named moved lines, with every behaviour test passing);
  ThreadSanitizer 161, pass, no reports; AddressSanitizer 161, pass, no reports (both with engine, tests and
  scanned sources from `b11c711`, builds checked to be instrumented). What changed in the suite:
  - Forged journal rows now carry the volume's UUID. A forger who knows the disk writes it as easily as the
    numbers, and without it a forged row is refused for naming no volume and never reaches the proof it is aimed
    at. It is written in one place (`SQLiteProbe.exec`: after any statement that writes an identity, the UUID of
    the mounted volume each number belongs to). With it, every "must stay" forgery still stays and every control
    still goes, for started and failed steps; the forger's reach (SR-I5) is unchanged.
  - SEC-057 and SEC-058 retested without wrappers, see the table. The swapped-disk test now also brings the
    first disk back and requires a true undo; the numbers collided in all four runs.
  - `everyChangeAsksTheVolumeAtTheChangeItself` (new): from the list of changes, not of checks: the six actions
    of the choke point each reach `prove` or `proveTarget` for every place they change, both proofs and the
    copy's folder check ask the volume, both tag writes go through `openItem` which asks it, the engine never
    calls the tag functions that take an identity at that moment, and a function the list does not know fails.
  - `volumeNumbersAndInodesAreComparedOnlyWhereReviewed` (new): at `2b5b775` the engine compared a volume number
    or an inode directly on about thirty lines; at `85fd7ee` twelve are left, each listed with its reason (the one
    place that decides, after both UUIDs; "is this item on its folder's mount"; the same descriptor twice; which
    way to move between two open places; where a mount begins). The four kinds of line the faults went through
    are fed to the fence inside the test and each is seen. A new direct comparison fails the suite.
  - Older fences re-pinned to the commit; the journal upgrade test also removes the volume columns (schemas 1
    to 4 upgrade, each column once, no copy proved).
  - Killed folder copies: 0 of 16 left a copy folder in these four runs. The engine lead saw 2 of 6 once in a
    loaded whole run and suspects the window between making the copy folder and journaling it; not reproduced
    by me, not explained, kept in view.
  Not covered by me: AS-053 (it needs the link seam; the engine lead's and the data-integrity lead's tests);
  undo of a tag on a refused volume (hers); a real stick; a clone of a disk; the scan's cost with one more
  system call per folder (the soak has to be measured again, which the full check does).
- **`87e69ab` and `2b5b775` (17:25; X1 the kind of the original journaled and the cleanup proof decided on the
  child's own descriptor, X2 link targets as bytes, X4 volumes refused by capability, X5 the volume asked through
  the item's folder).** Whole suite on the engine of `2b5b775`, jailed: plain 157 tests in 31 suites, pass, no
  known issue (tests from the working tree, committed unchanged as `051a0c9` right after); ThreadSanitizer 157,
  pass, no reports; AddressSanitizer 157, pass, no reports (both with engine, tests and scanned sources from
  `051a0c9`, builds checked to be instrumented). I ran nothing on `87e69ab` alone. New in the suite:
  - `theCleanupProofIsDecidedOnTheChildsOwnDescriptor`: the choke point reads no kind flag from an identity it
    was handed, except on the two reviewed lines of the copy; the lines that decide from the child's descriptor
    are pinned; recovery takes the strict rule for everything but a journaled "file"; a kind read from the
    journal is one of three words or nothing; a link's target is read on one line, as bytes.
  - `theVolumeIsAskedWhereReviewedAndTheAnswerFailsClosed`: the eight calls of the volume check (the gate for a
    move, a Trash step and a tag; undo's preflight; the mover) are reviewed lines with their counts, so a step
    that stops asking fails the suite; the lines that refuse when the volume cannot be asked, does not answer,
    or does not say yes to both capabilities are pinned, as is the non-optional sentence function; the check by
    format name is gone. X5: no call passes anything but the item's folder or a folder the caller resolved, and
    the helper opens only a folder (O_DIRECTORY) and otherwise asks by path without following. Control: the
    guard is run, inside the test, on the three lines of `87e69ab` as they were, and names each.
  - Forged kind (in `forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch`, for a started and for a
    failed step): a real copy folder whose folder child holds a file the original lacks, with the journal
    claiming the original was a file, nothing, a fourth word, a link, or truthfully a folder: left in all ten
    runs, the step saying it "holds something that is not proved to be only this step's own copy". Control: the
    same child without the extra file, true kind: removed to the test-owned Trash, original untouched. Not run
    against `53d615f`, where X1 was: the forgery writes a column that commit does not have.
  - What a journal forger can still reach here, now a test and not a sentence: a folder with the engine's name
    for that run and step, in the destination's own folder inside the added folders, that is empty or holds
    exactly one regular file whose volume and inode the forger wrote. It goes to the Trash. By design (a regular
    file passes on its journaled identity); whoever can put a file into such a folder can already move it.
  - `journalsOfEarlierVersionsAreUpgradedAndProveNoCopy` now also removes `original_kind`: schemas 1 to 4 all
    upgrade, each column once, rows unchanged, no copy proved.
  Not covered by me: a real exFAT, FAT or network volume (the data-integrity lead's tests use exFAT and FAT
  images; nobody has a network share inside the jail); a real iCloud placeholder; whether the capability answer
  is read correctly on a volume that lacks one of the two (only the fail-closed lines are pinned).
- **`53d615f` (16:25; AC8 narrowed to "proved empty", cleanup accounted for all the way down, AC9 proved equal,
  pipes refused, exFAT and FAT destinations refused).** Whole suite, engine, tests and scanned sources from one
  commit, jailed: plain 155 tests in 31 suites, pass, no known issue; ThreadSanitizer 155, pass, no reports;
  AddressSanitizer 155, pass, no reports. Still true on it: 0 of 4 killed folder copies left hidden (3 in the
  destination's Trash, 1 killed before a copy folder existed), so the new cleanup rule keeps SEC-054 fixed; a
  folder moved to another volume arrives with 0 differences; the pipe-in-a-folder move fails cleanly and leaves
  nothing. Three fences added to the source scans for this commit, each reading 0 unreviewed:
  - `noOpenInTheEngineCanWaitOnAPipe`: every `open` and `openat` in the engine carries on its own line a flag that
    cannot wait on a pipe (O_NONBLOCK, O_DIRECTORY, or O_CREAT with O_EXCL), or is one of eight reviewed lines:
    six pass a `flags` variable, and every assignment of open flags to such a variable must itself carry
    O_NONBLOCK; two open the app's own lock and journal files. This is the fault the readers found twice (10:53,
    15:05) and no test of mine reached. Control, by hand and not by running the test: the same rule applied with
    a search to the sources of `fa75120` names the three link opens of that commit (`O_RDONLY | O_SYMLINK |
    O_CLOEXEC`, FileOps.swift 175, 178, 179), which are the blocking opens the second vendor found at 15:05; on
    `53d615f` the search names only the eight reviewed lines.
  - `everyCallIntoTheChokePointIsReviewed`: the fourteen calls into `UserFiles` from the mover, undo, apply and
    recovery are reviewed lines. The choke point proves what it is handed; AC4, AC5 and S1 to S3 were callers
    handing it something they had not proved, so a new caller now fails the suite until it has been read.
  - `cleanupRulesAreBuiltOnlyWhereReviewed`: the two wide contents rules (`.atMost`, `.atMostCopyOf`) are built on
    four reviewed lines, in the mover and in recovery; `.anything` is never written out; the two proofs behind them
    are called only from the choke point. (Corrected 17:10: at this commit the recovery line among them could
    never be reached, which is X1, found by the first reader at 16:06 and not by me; see Mistakes.)
  Read, not measured: the proof of "equal to the source" reads the leftover copy byte for byte, synchronously,
  inside the Trash action. After an interrupted copy of a very large folder the next launch pays for that
  comparison before anything else happens with the journal. Safe; possibly slow; nobody has timed it. And it gives
  up at 256 levels of nesting or when it runs out of descriptors, leaving the folder and naming it.
- **`fa75120` (15:20; AC8, AC9, the "copy was checked" mark, the older-record wording).** Whole suite, engine,
  tests and scanned sources from one commit, jailed: plain 152 tests in 31 suites, pass, no known issue;
  ThreadSanitizer 152, pass, no reports; AddressSanitizer 152, pass, no reports. What my suite adds for it:
  - **The four test seams in the choke point are fenced by name** (`betweenCaseSteps`,
    `betweenFileCreateAndIdentity`, `betweenFolderCreateAndOpen`, `betweenLinkCopyAndIdentity`): each declared once
    and called once in `UserFiles.swift`, assigned nowhere under Sources; any other hook of that shape fails the test.
  - **A forged "checked" mark.** With the copy's true volume and inode but the mark at 0 or absent, the named file is
    not adopted: the step stays uncertain and says the copy "was never checked, so undo leaves it alone". With the
    mark set (the control) it is adopted. The three wrong-volume cases now carry the mark, so they differ from the
    control in the volume alone.
  - **A schema 4 journal from before the mark** (it numbered itself 4 and lacked the column) opens, gains the column
    once, keeps its rows and integrity, and proves no copy; schema 1, 2 and 3 as before.
  The folder and link cases themselves are driven through the seams by the data-integrity lead's tests, not mine.
- **`bc8fc33` (14:30; the second vendor's AC4 to AC6 and the sweep items S1 to S3; journal schema 4).** Whole
  suite, engine from the commit, jailed: plain 152 tests in 31 suites, pass, no known issue; AddressSanitizer 152,
  pass, no reports; ThreadSanitizer 152, pass, no reports (its first run was 151 of 152 with no reports: the one
  failure was my own new guard saying its case had not been reached, see Mistakes). What my suite adds for this
  commit:
  - **Check Again and a folder removed during the batch (AC6).** 151 uncertain steps; a second connection holds
    the journal's write lock once the first step is recorded, the last step's folder is removed from the app, the
    lock is let go. On `bc8fc33` that step stays uncertain and the sheet says its folder has to be added again. The
    same test fails on `0d432c9`, where the step was recorded done: run there on purpose, to know that the test
    still catches the fault after I rewrote it.
  - **Forged copy volume (AC5 from the journal side).** A forged interrupted cross-volume step names a file inside
    the added folder as its copy, by its true inode, with the copy's volume missing, a number that is no volume's,
    or the number of another real volume: not adopted in any of the three, the undo preview promises 0, undo
    restores 0, the file untouched. The control, with the file's true volume, is adopted, so the forged step
    reaches the new comparison. That control is also the limit: a journal forger can name an item INSIDE the added
    folders as a run's copy, and an undo the user then chooses sends it to the Trash.
  - **Journals of earlier versions.** Schema 1, 2 and 3 journals (today's journal with the columns each lacked
    removed) open, read schema 4 afterwards with every column exactly once, keep their rows, pass the integrity
    check, keep the recorded path, and prove no copy: the old interrupted cross-volume step is not adopted.
- **Recovery of failed steps, from the forged-journal side (`8017bf8`, AS-038).** Since that commit recovery also
  removes the copy folder of a step that FAILED, under the same proofs as for an interrupted one. Every forgery of
  `forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch` now runs twice, with the step forged "started" and
  forged "failed", and in both: a never-added folder named as the copy folder with its true volume and inode stays;
  an ordinary folder inside the added folders stays; a folder with the engine's own name holding a file the journal
  does not know stays, also with two files and one of them named as the copy; and an EMPTY folder with the engine's
  own name and true identity OUTSIDE the added folders, with the destination forged beside it, stays (there only the
  choke point's containment question is left to refuse it, and it does). A control proves the refusals mean
  something: the same forged entry with the same empty folder INSIDE the added folders is removed to the
  test-owned Trash in both states, and the step says so. That control is also the whole of what a journal forger
  can still reach here: an empty folder that carries the engine's own name for that run and step, inside the added
  folders, goes to the Trash. Two weaknesses of my own earlier test, fixed with this: the "ordinary folder inside"
  forgery had stopped reaching the name proof when the journal gained the volume column (it was refused for the
  missing volume instead), and there was no case in which everything held except the place.
- **A folder moved to another volume arrives as it left (`6b0791a`,
  `crossVolumeFolderMoveKeepsContentsModesAndAttributes`).** The folder path changed in that commit (top made first
  with mode 0700, items copied in, the folder's own attributes last), so this is new: 0 differences in names,
  bytes, link text, modes (0750 on the folder, 0700 on an inner folder, 0640 on a file), extended attributes, the
  Finder tag and times, folder times included; nothing hidden left in the destination; the original in the
  test-owned Trash; and undo brings back a folder with 0 differences. Not compared: a link's own mode and time,
  access lists.
- **The journal side of F2 (`5f75484`).** A forged interrupted entry that names a folder carrying the engine's own
  temporary name for that run and step, with its true identity, is left alone when the folder holds a file the
  journal has no record of, and when it holds two files with one of them named as "the copy"; the step says where
  it is (`forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch`, third forgery). What a journal forger can
  still reach after this: a folder inside the added folders that carries exactly such a name and holds nothing, or
  exactly one item the forger names. It goes to the Trash, not away. Only the engine makes folders with that name.
- **A pipe inside a folder moved to another volume (`5f75484`).** The move comes back (the copy fails with
  "Operation not supported"), the step is recorded as failed, the file beside the pipe is intact at its place
  (`folderHoldingAPipeMovedToAnotherVolumeComesBack`). On `5f75484` the copy folder was left behind there too (SEC-054
  without a kill); on `6b0791a` nothing hidden is left, and the test requires that.
- **The test seam in the choke point** (`UserFiles.betweenCaseSteps`, in the engine lead's next commit): a hook
  called between the two renames of a case-only rename, compiled into the release build as well. In shipped code
  it is declared once, called once and assigned nowhere, so it is always nil in the app; a test fails if that
  changes (`theTestSeamInTheChokePointIsNeverSetByShippedCode`). Compiling it out of release builds would be
  cleaner still; noted to the engine lead, not a finding.
- **A folder killed while being copied to another volume (`5f75484`).** Eight kills over two runs: the original
  intact at its place every time, nothing under the final name, nothing in any Trash, and the leftover named in the
  step's message. What is not clean is the leftover itself: SEC-054.
- **Sanitizers on the final engine of the night (`d6c82aa`, 08:30 local, whole suite, jailed):** ThreadSanitizer
  134 tests in 31 suites, all pass, no reports; AddressSanitizer 134 tests, all pass, no reports. The same two runs
  were also clean on `bfe4f63` (131 tests) and `de02c94` (133 tests), the commits that reworked undo for the preview.
- **Sanitizers on `b216644` (07:05 local, whole suite, jailed, builds checked to be
  instrumented):** ThreadSanitizer 126 tests in 29 suites, all pass, no reports. AddressSanitizer 126 tests, all
  pass, no reports; in that build the SEC-049 memory bound is printed as not judged, because AddressSanitizer's
  allocator does not report live heap (it read 5.8 GB after 24 small previews), and the plain build judges it.
  Earlier runs:
- **AddressSanitizer**: whole suite at `de93133` (91 tests), on `dcc0962` (111 tests) and on `512cbf3` with all
  fixes (113 tests): no reports. **ThreadSanitizer**: whole suite on engines `9e290eb` (102 tests), `dcc0962`
  (111 tests) and `086c402` with all fixes (114 tests in 24 suites, all passing): no reports. Both work with the
  Command Line Tools (`swiftc -sanitize=address` / `-sanitize=thread`). Child processes are covered only through
  their exit status.
- **Write jail** (Astra's `write_jail.py`, M6): reviewed and probed with nine extra canaries under its own profile.
  Denied, as it should be: setxattr, chmod, utime, truncate, unlink and mkdir outside; rename out; hard-linking an
  outside file in; writing through a symlink. Notes: (1) a denied write is invisible to a test, so an escape test
  must aim at a folder inside the jail root or it passes for the wrong reason (mine now do); (2) `~/.Trash` is
  writable by design, so test discipline, not the jail, keeps fixtures out of the real Trash; (3) `.build` is wholly
  writable, including built apps: narrowing it to the test output folders would be tighter; (4) it is a write jail
  only: tests can still read anything.
- **Scripts** (M6): `build.sh`, `test.sh`, `bundle.sh`, `smoke.sh`: no injection path found (zsh does not word-split
  the unquoted variables; the paths with a space are quoted), version and build validated before they reach XML, no
  network, hardened runtime on both variants, entitlements verified after signing.

## Not checked yet (do not assume)
- **SEC-059 and SEC-060 (2026-12-15): read, not run.** Neither the forged-list chain nor the SEC-060 effect has a
  test. Unknown: whether a non-sandboxed app's scoped bookmarks are bound to the app (P-2's probe), and whether
  macOS asks the user before the non-sandboxed app reads a forged folder in Desktop, Documents or Downloads (a
  privacy prompt would narrow SEC-059 there; I did not look).
- **The sandboxed build: launched by Sonnet, not by me.** `scripts/sandbox-test.sh` (4c08bef) reports a real
  sandboxed run: folder grant, apply, relaunch with the bookmark restored, undo, and refusal of a never-granted
  folder. I read the script (see SEC-047) but did not run it or verify its output. Since 08:50 the same script
  also covers one Trash case, run by the app lead and not by me: a file moved to the real Trash by the sandboxed
  app and brought back by undo. Cross-volume moves under the sandbox are still untested. Notarization is out of
  reach here (no Developer ID).
- **Soak** (now run, numbers below; it is opt-in with `SQUAREDAWAY_SEC_SOAK=1` because it takes 25 minutes). At 20,000 files in one flat folder (engine `9e290eb`, before
  Opus's performance commit 38cafdc): first level listed in 0.75 s; plan 279 s (the quadratic conflict pass that
  38cafdc replaces); apply 66.7 s (3.3 ms per file, each with fully flushed journal commits); undo 38.4 s; all
  20,000 restored; 7 open descriptors and 189 MB resident after the cycle. Second cycle: plan 284 s, apply 79.5 s,
  undo 79.3 s, all restored, still 7 descriptors, 273 MB.
  **Four cycles on the engine after 38cafdc (tests f22359e), 20,000 files:** first level 0.38 s; plan 4.1 to 4.4 s
  (was 279 s); apply 39.9 / 47.6 / 90.7 / 36.4 s; undo 27.6 / 32.7 / 34.4 / 21.9 s; all 20,000 restored each
  time; descriptors 7 / 7 / 7 / 7; resident memory 94 / 99 / 78 / 98 MB. Memory and descriptors are flat and there
  is no slowdown trend (the times vary with what the other panes were running).
  **100,000 files in one flat folder, three cycles (engine with 38cafdc, 01:43 local):** first level 2.3 s; plan
  25.1 / 30.0 / 24.7 s; apply 187 / 311 / 231 s (about 2 to 3 ms per file); listing the 100,000 moved files 4.0 /
  4.6 / 6.7 s; undo 195 / 140 / 200 s; all 100,000 restored each cycle; descriptors 7 / 7 / 7; resident memory
  102 / 103 / 102 MB; journal 192 MB after the three runs (SEC-045). Memory and descriptors are flat at this size
  too. Listing a 100,000-entry folder is not instant; that is a performance note for the engine lead, not a safety
  matter. My sanitizer runs were sharing the machine during cycles 1 and 2.
  **Is the slow listing a regression? No, it is the busy machine** (`PerfProbeTests`, 02:00 local, same build for
  both engines, system load average about 85 from the other panes throughout). Current engine `161e7ee`: 2.1 to 4.1 s
  per listing of 100,000 entries, 6.1 to 7.4 s with 28 extra busy threads. Engine before the speed-up (`d5bac42`):
  3.9 to 4.4 s, and 14.3 to 19.2 s with the same extra load. So the current engine is about twice as fast, and the
  5 to 7 s seen in the soaks matches its loaded figure. Where the time goes, measured with the same primitives:
  reading the folder 0.3 s, `lstat` per entry 0.6 s, the Finder-tag attribute per entry 2.5 s, Finder-order sort
  0.5 s. Reading tags only when a row is shown or a rule needs them would remove most of it.
  **Phase D: the memory numbers above do not show what I said they showed.** Every "resident memory" figure in this
  section was one sample per cycle, taken while that cycle's own plan, run, listing and undo report were still held,
  of a counter that falls when pages are compressed and rises with free memory the allocator keeps. It read
  102 / 197 / 103 MB in one 100,000-file soak and 384 / 134 / 435 MB in the Phase D release check (which failed on
  it) with nothing leaking. Since 7079c2d the soak judges **live heap** (bytes allocated and not freed, from
  `malloc_zone_statistics`), sampled after each cycle has returned, with the same rule and the same 64 MB limit, and
  it first proves the instrument (64 MB held in small blocks reads 0 -> 65 -> 0 MB). I tried `phys_footprint` and do
  not judge it: over 24 cycles of 5,000 files it wandered 19 to 51 MB with no trend, and
  `malloc_zone_pressure_relief` returned nothing in any sample, so the allocator's share cannot be removed.
  **100,000 files, three cycles, corrected measure (engine sources `eb01a07`, tests 7079c2d, 03:38 local): pass.**
  All 100,000 planned and restored each cycle; descriptors 7 / 7 / 7; plan 29 / 31 / 31 s; apply 182 / 170 / 163 s;
  listing 3.3 / 3.4 / 2.7 s; undo 131 / 125 / 112 s. Live heap after each cycle 15.4 / 24.6 / 33.7 MB.
  Printed, not judged: peak footprint during the cycle 391 / 445 / 474 MB, resident 498 / 278 / 485 MB, malloc
  holding 476 to 500 MB from the system with 32 MB in use at the end.
  Two observations for the engine lead, neither a finding. (1) **Steady growth, cause located at 04:42: not a
  leak.** 9.1 MB more stays allocated after each 100,000-file cycle (93 bytes per file), and it did not level off in
  a test loop. It is the name list that `FileManager.contentsOfDirectory(atPath:)` returns
  (`FileSystemScanner.swift:42`): an autoreleased object, which stays in the calling thread's pool until that
  thread goes idle. Measured at 20,000 files in one folder (scratch probes, engine `ebf62ef`): the listing in a tight
  loop adds 620 to 760 KB each time, linear over 40 listings (0.5 -> 27 MB, 31 bytes per entry); the same work
  inside `autoreleasepool { }` adds 0; with the thread left idle for 100 ms between listings the heap falls back
  (9.9 -> 2.7 MB); `contentsOfDirectory` alone shows the same 622 KB, and 0 inside a pool. The soak does three
  listings per cycle on threads that never idle for 17 minutes; the app idles between user actions, so there the
  names are freed. Recommended and done: the engine lead wrapped the listing (and the per-item Trash calls) in
  `autoreleasepool` in `19e9e17`. **Retested 06:40 local, pinned soak, 100,000 files x 3 cycles on `19e9e17`: pass,
  and live heap is now flat: 1.80 / 1.76 / 1.77 MB after the three cycles (6 KB per cycle; before the change
  15.4 / 24.6 / 33.7 MB, 9.1 MB per cycle).** All 100,000 planned and restored each cycle; descriptors 7 / 7 / 7;
  plan 30 / 30 / 27 s; apply 190 / 200 / 186 s; listing 3.5 / 3.0 / 2.3 s; undo 196 / 154 / 122 s. The soak's rule
  (last cycle within 64 MB of cycle 1) now holds for any number of cycles, with no test change. What the change did
  NOT do, and I had said it should: lower the peak. Peak footprint during a cycle is 434 / 434 / 497 MB, the same
  as before (391 / 445 / 474). So the working set is not the listing names. (2) **Working set:** a 100,000-file
  cycle peaks at 400 to 500 MB of footprint, before and after `19e9e17`. Whether that is higher than it was before
  the night's last engine commits I cannot say: the old numbers were resident size at one instant. I had pointed at
  missing autorelease pools as the first place to look; the pools are in now and the peak did not move, so that
  guess was wrong. The likely bulk is what a cycle has to hold at once (a 100,000-item plan, the run and its journal
  rows); I have not measured that split. It is a size, not growth, and no file depends on it.
- **A true mid-copy unmount**: in `destinationUnmountedMidCopyNeverLosesSource` the 256 MB move finished before the
  forced detach took effect on this Mac, so the test verified the completed-move outcome. The SIGKILL test covers an
  interrupted copy; a volume that disappears during the copy itself has not been observed.
- **10,000-deep nesting**: only 1,500 levels. Building 10,000 with `mkdirat` takes over 10 minutes on APFS.
- **Power loss** (SEC-020), **case-sensitive volumes**, **network volumes**, **iCloud Drive with real placeholders**.
- **The app's UI paths** beyond source reading: drag and drop, Quick Look and the preview sheet were not driven by
  me (Astra's app-model probes cover the plan-to-apply path).
- **Folder contents during a folder move**: by contract only the top-level identity is validated.
- **The Markdown question on other macOS versions.** The probe recorded under "Checked and found clean" (a name
  interpolated into a text literal is shown as written) ran on this Mac's system only. The app's minimum is macOS
  14; I have no machine with it. The source fence does not depend on the answer.
- **Copy folders that the AS-038 decision leaves out** (the second reader's note, not tested by me): one left on a
  step recorded as done (the publish worked and the discard was refused), one left by an undo, and one whose run
  has since been pruned from the journal are named at the time and not looked at again.
- **A killed copy of a link, and the instant between making a copy's top item and journaling it**: neither was
  observed (see SEC-054).
- **Names stored decomposed (HFS+) and attributes kept in `._` files (exFAT)** in the copy folder's contents check:
  the second reader's remark, on the backlog; not tested by me.
- Apple's frameworks and Quick Look generators: out of scope (`THREAT_MODEL.md`).

## Mistakes of mine this pass (so nobody repeats them)
- I read `FileOps.look` at `95e9f3d` and wrote it up as clean; the second vendor found C2 in it four hours later.
  I checked what the "absent" answer requires (the recorded path must lead to the same folder again) and listed
  the one comparison in the "present" branch as reviewed, with its reason. I did not ask what each ANSWER IS TAKEN
  TO MEAN by its callers: "present, but a different item" is taken as "the copy is gone", exactly like "absent",
  and it is not bound to the recorded path. The first reader made the same kind of miss on C1 ("what a failed
  read is taken to mean"). For a function that returns a verdict: list every answer, then for each caller what it
  does with each answer, and require the same proof for any two answers that lead to the same act.
- A status line of mine set off two watchers, 2026-11-29 00:37 to 00:42. My MACHINE TAKEN line named the
  hand-over phrase for the full check in its "next" field. The chief's watcher and the data-integrity lead's both
  fired on the words, and the chief nudged for a full check while my sanitizer builds were running and one of my
  documents was uncommitted. The data-integrity lead read the board instead of the nudge and waited, so nothing ran
  beside my builds and the ninth check started on a clean tree. Others match on my words: a hand-over phrase goes
  only in the line that hands over.
- Two tests of mine disagreed about the same instant for half a day, and one of them could have turned a full
  check red for nothing. Since `6b0791a` (11:40) my folder kill test allowed the engine's empty copy folder left
  by a kill that falls before its identity is journaled, and its comment said "for files and folders alike"; my
  file kill test went on requiring no hidden leftover at all. No run of mine hit the instant, so nothing showed
  it. The engine lead's once-seen leftover (19:46) was most likely that test meeting that instant under load; I
  saw the disagreement only at 21:18, reading my own two tests side by side. When I write down a limit, I now
  look for every test of mine that asserts the opposite. And when I aligned the test (2026-11-29), my first
  version passed 40 kills in which the allowed leftover never occurred, so the new rule had not run once; a rule
  that only ever sees the empty case is not tested. It now has a test without timing that feeds it the real
  leftover and seven near-misses. The same first version counted every kill twice in its summary note (40 kills
  printed as 80 outcomes); the assertions were not affected, and I caught it in the first run's output.
- X4, 17:25 to 18:56. I wrote, here, in the requirements (SR-I8) and to the owner, that version 1 refuses EVERY
  change on a volume it cannot check, and I fenced the eight places that ask the volume. The second vendor read
  the callers at 18:56: undo of a tag, recovery's removal of a leftover copy folder, and undo's two removals never
  ask. I had taken "every step" from the commit's own description and listed where the question is asked; I never
  listed the mutations and looked for the question at each. A fence over call sites shows where a check is, not
  where it is missing: for "X happens at every Y", start from the list of Y. The same lesson as SEC-048 above,
  third time.
- X1, 16:06 to 16:25. The first reader posted at 16:06 that on `53d615f` recovery could never pick the strict
  cleanup rule: the journal did not record what kind of item the original was, so the condition in front of that
  rule was false for every step. I did not read that line before my result of 16:19 or my text here of 16:25,
  which said the class question was "with the reader" when the reader had already answered it: not closed. And my
  new fence `cleanupRulesAreBuiltOnlyWhereReviewed` listed the recovery line as reviewed. I had read the line and
  not what selects it. A fence that pins a line says the line is where it was, never that it is reached; and
  before any result line I now read every board line since my last one, from every pane, with no filter by name
  (the filter I used left the first reader out). This is the second time today a result of mine was posted over
  a line I had not read (SEC-056 was the first).
- The first version of my AC6 guard depended on timing: it watched the journal for the first steps and then removed
  the folder. On a quiet machine the folder went at step 5 to 8 of 151; under ThreadSanitizer the whole batch had
  finished first. What saved the result was that the test checks that its case was reached and fails if not, so it
  failed loudly instead of passing for nothing. It now holds the journal's write lock while it removes the folder.
  After rewriting it I ran it against the engine with the fault, where it has to fail, and it does.
- Three times today I took the machine a minute before the chief's routing line said whose turn it was (11:35,
  11:57, 14:10). Each time nothing of mine had reached a test and I stopped at once. After an engine commit I wait
  for the routing line.
- I read the line behind AC5 and did not file it. At about 10:55, reading `Recovery.settle` for the F1 to F5
  commit, I noted that a cross-volume copy is recognised by its inode alone, with no volume ("a copy lives on the
  other volume"), and reasoned only about when that inode can appear at the destination. I did not ask what else
  can carry the same number: another volume mounted at the same path. The second vendor's read filed it at 13:57
  (a same-inode item on another volume is adopted as the run's copy, and undo then trashes it). A comparison that
  is weaker than the identity the journal holds is a finding when it is seen, not a remark to oneself.
- My fix check for SEC-055 covered one item at a time. Check Again works through a batch with one list of added
  folders read at the start and journal writes in between; a folder removed mid-batch is still treated as added
  for the later items (AC6, the second vendor again). I had tested "the folder is not added" before the batch, never
  during it.
- My source fence had two holes that I did not see and a second reader did (13:37): it was blind to
  `Darwin.unlink(path)` and every other module-qualified call, and two of its rails trusted five files whole and
  let a source comment excuse its own line. I had written "nothing is exempt by default" at the top of that file.
  Nothing had gone through either hole. The fence that guards the engine needs the same independent read as the
  engine; I had asked for none.
- A test of mine grew weaker without my noticing. The SEC-053 forgery "an ordinary folder inside the added
  folders, true identity" was written when the journal recorded only the copy folder's inode. When it also began to
  record the volume, my forged entry (no volume) was refused for that, earlier, and no longer reached the proof it
  was written to test (the name). It kept passing. Found at 12:35 while preparing the failed-step cases; the
  forgeries now write volume and inode, and a control case (an entry that must succeed) shows that the forged
  entry reaches the code under test. A refusal test needs a control, or it can pass for the wrong reason.
- At 12:45 I posted "146 tests pass" when the whole run had been 145 and the 146th had been run on its own.
  Corrected on the board in the next line.
- At 11:35 I posted "running now" on the status board before reading the chief's newest line, which gave that slot
  to another pane. Nothing had started and I corrected it within a minute. At 11:57 I started a sanitizer build a
  minute before the quiet-tree order for the full check; I stopped it at once, before any test ran. With one build
  or test allowed at a time, the board's last chief line is read immediately before taking the machine, not after.
- A 10,000-level fixture hung the release check (quadratic `mkdirat`); now 1,500.
- Two of my runs left fixture data in the owner's real `~/.Trash`: a second 256 MB `large*.bin` (the first came from
  the same test run by Opus), and empty `dest*` folders from the fuzz test. Fixed in a49db3d: any test whose passing
  path trashes runs on a disk image the test owns and asserts the Trash path is on it. I did not delete anything from
  the real Trash; that is the owner's folder.
- My containment helper used `hasPrefix` (the SEC-040 bug). Fixed in 99a49e5.
- I closed "undo trusts the journal" (SEC-048) on two forged shapes, a move and a Trash restore, and wrote that no
  Medium was open. A third shape, the cross-volume cleanup, was open the whole time (SEC-052). Three full greens of
  the release gate passed over it. It was found by a second reader who was told not to look at my tests. When a
  finding is "X trusts Y", the retest has to list every place X reads Y, not the places the first proof used.
- The soak's memory check could not tell flat from not flat (one resident-size sample, taken mid-cycle). I reported
  "memory flat" on it three times, and it then failed the Phase D release check with nothing leaking. Replaced in
  7079c2d; the corrected measure then showed a small real growth the old one had hidden, and led to SEC-049.
  A check has to be shown to detect the thing before its silence means anything: the soak now does that first.
- My disk-image fixture waited on `hdiutil` with no time limit. At 03:48 the `newfs_apfs` step inside
  `hdiutil create` went to sleep for good (0% CPU, waiting on the kernel) and held the whole suite for ten minutes,
  until I stopped that one process of my own; the test that needed the image then failed, as it should. The fixture
  now gives each `hdiutil` call 90 seconds, stops a stuck one from its deepest helper up, and tries a fresh image up
  to three times, printing each retry. This is a hazard of this Mac tonight, not of the app: another suite's
  `ArborSafety` image has been stuck the same way since about 01:10 (processes left alone, they are not mine).
