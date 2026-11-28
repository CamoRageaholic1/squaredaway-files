# Name check

Draft. Stays in this repo. Not for posting.

Checked 2026-11-27. "Arbor" is a working name. This note records public pages and API responses opened that day. It is not a trademark opinion and it is not a legal clearance. A zero from one of these searches is not a finding that a name is free to use.

## Verdict

**Rename** before a public repository or a Homebrew formula. "Arbor" is not a clean keep.

The qualifier "Arbor Files" is a poor substitute: [File Arbor](https://filearbor.com/) already sells a rule-based file organizer for Windows and macOS under that shape of name.

After these Arbor checks were made, `docs/STATUS.md` and `docs/CONTRACT.md` recorded the owner's decision: the product name is SquaredAway. The check of that name is in the last section. It is a hard conflict with a shipping product, and it is not a clearance. The eight other names were candidates only. None of them is asserted to be clear, and none of them was searched at the trademark office.

## File Arbor, same category

[https://filearbor.com/](https://filearbor.com/) returned the homepage on 2026-11-27. The title was "Automatic File Organizer for Windows & Mac | File Arbor". The description on the page was: "File Arbor automatically organizes your downloads, documents, and files into folders. Set rules once, stay organized forever." The page showed "Version 1.4 · Windows and macOS".

The page showed a free download and a Pro plan at $24.99, one-time. It also showed a Black Friday price of $17.49 with the code BF30. Those prices are what the homepage displayed that day.

The saved HTML did not contain `apps.apple.com`, Setapp, or the words "Mac App Store". File Arbor was not among the 14 Mac App Store results for the search below. That is the search result, not a proof that Apple has no listing under some other query.

## Mac App Store and iOS App Store

iTunes Search API, opened 2026-11-27:

- [macSoftware, term arbor, limit 25](https://itunes.apple.com/search?term=arbor&entity=macSoftware&limit=25) returned `resultCount` 14.
- [software, term arbor, limit 25](https://itunes.apple.com/search?term=arbor&entity=software&limit=25) returned `resultCount` 24.

Mac results whose names sit on "Arbor":

| App | Seller | Genre | Version and date returned by the API | Listing URL returned by the API |
| --- | --- | --- | --- | --- |
| Arbor LDAP Browser | Jerry COMBS | Developer Tools | 3.7.3, 2026-11-09 | [id6759270047](https://apps.apple.com/us/app/arbor-ldap-browser/id6759270047?mt=12&uo=4) |
| ArborPro LDAP Browser | Jerry COMBS | Utilities | 3.7.3, 2026-11-09 | [id6802792427](https://apps.apple.com/us/app/arborpro-ldap-browser/id6802792427?mt=12&uo=4) |
| Arbor Vitae | KEREM PERCIN | Business | 1.8, 2026-11-25 | [id6811034417](https://apps.apple.com/us/app/arbor-vitae/id6811034417?uo=4) |
| Archive Reader for Safari | Arbor Apps LLC | Productivity | 1.1, 2025-07-16 | [id6747646892](https://apps.apple.com/us/app/archive-reader-for-safari/id6747646892?mt=12&uo=4) |

The other Mac hits were trees, landscaping, a log calculator, puzzles, or the name ArboRefD. They are in the API response. They are not file organizers.

The LDAP browser is the close Mac collision: the bare name Arbor, in Developer Tools. ArborPro is the same seller's second app. Arbor Apps LLC is a seller name on a Safari extension, a different product.

iOS titles from that software search that use Arbor as a product name, rather than the city Ann Arbor, included Arbor: Lower your energy bill (Arbor Energy Holdings, Inc., Finance), Arbor Parent App (Arbor Education Partners Limited, Education), several banking and property apps, and ArborCore (seller DAVID KRISTOPHER MARTIN, Business, [id6821204468](https://apps.apple.com/us/app/arborcore/id6821204468?uo=4)). ArborCore is a different product. The name collides with the engine module name in this repo. The full 24 titles are in the API response linked above.

The iTunes Search API returns a ranked list. A name missing from it can still have a listing.

## GitHub

[https://api.github.com/orgs/arbor](https://api.github.com/orgs/arbor) returned 200. Login `arbor`, type Organization, name "Arbor Networks", 56 public repositories, `created_at` 2012-11-07T16:49:04Z, `html_url` [https://github.com/arbor](https://github.com/arbor).

[Repository search `arbor in:name`, sorted by stars, 20 per page](https://api.github.com/search/repositories?q=arbor+in:name&sort=stars&per_page=20) returned `total_count` 4440 and `incomplete_results` false. Highest results in that response:

| Stars | Repository | Description in the response |
| --- | --- | --- |
| 3721 | [jameskerr/react-arborist](https://github.com/jameskerr/react-arborist) | The complete tree view component for React |
| 2657 | [samizdatco/arbor](https://github.com/samizdatco/arbor) | a graph visualization library using web workers and jQuery |
| 1630 | [t59688/arboris-novel](https://github.com/t59688/arboris-novel) | AI 写作伙伴，点亮你的创作灵感 |
| 1157 | [RUC-NLPIR/Arbor](https://github.com/RUC-NLPIR/Arbor) | A generalist autonomous research agent — runs experiments, researches, and iteratively optimizes, autonomously. |
| 849 | [penso/arbor](https://github.com/penso/arbor) | Run agentic coding workflows in a fully native desktop app for Git worktrees, terminals, and diffs. |
| 372 | [npm/arborist](https://github.com/npm/arborist) | npm's tree doctor |
| 333 | [MichaelMure/Arbore](https://github.com/MichaelMure/Arbore) | Friend-to-friend filesharing app to save the world from dystopia |

Repo pages opened again the same day, star counts unchanged from that search response where they overlap:

- [https://api.github.com/repos/penso/arbor](https://api.github.com/repos/penso/arbor): 849 stars, license MIT, description as above. This is a native desktop developer tool named Arbor.
- [https://api.github.com/repos/samizdatco/arbor](https://api.github.com/repos/samizdatco/arbor): 2657 stars, graph visualization library.
- [https://api.github.com/repos/arbor-sim/arbor](https://api.github.com/repos/arbor-sim/arbor): 138 stars, license BSD-3-Clause, "The Arbor multi-compartment neural network simulation library."

`react-arborist` and `npm/arborist` are not the exact repository name `arbor`. They matter because both use the arbor name for a tree tool. Arbore is a different spelling, and it is a filesharing app.

## Homebrew

No core formula and no core cask named `arbor` on 2026-11-27. These returned HTTP 404:

- [https://formulae.brew.sh/api/formula/arbor.json](https://formulae.brew.sh/api/formula/arbor.json)
- [https://formulae.brew.sh/api/cask/arbor.json](https://formulae.brew.sh/api/cask/arbor.json)
- [https://raw.githubusercontent.com/Homebrew/homebrew-core/master/Formula/a/arbor.rb](https://raw.githubusercontent.com/Homebrew/homebrew-core/master/Formula/a/arbor.rb)
- [https://raw.githubusercontent.com/Homebrew/homebrew-cask/master/Casks/a/arbor.rb](https://raw.githubusercontent.com/Homebrew/homebrew-cask/master/Casks/a/arbor.rb)

A third-party tap does use the name. [penso/arbor README](https://raw.githubusercontent.com/penso/arbor/main/README.md) says `brew install penso/tap/arbor` under "Homebrew (macOS)". The tap repository [penso/homebrew-tap](https://github.com/penso/homebrew-tap) contains [Casks/arbor.rb](https://raw.githubusercontent.com/penso/homebrew-tap/main/Casks/arbor.rb), opened the same day. That file is `cask "arbor"`, `name "Arbor"`, `desc "Desktop Git worktree manager"`, `version "20260316.01"`, `depends_on macos: :ventura`, and it installs `Arbor.app`. There is no `Formula/arbor.rb` on the `main` branch of that tap (the raw URL returned 404).

This check did not scan every third-party tap. Core is empty for the exact name. One public tap is not.

## Swift Package Index

[https://swiftpackageindex.com/search?query=Arbor](https://swiftpackageindex.com/search?query=Arbor) returned a page whose visible results were three packages. None is named Arbor.

| Package | Repository on the page | What the page said | Activity and stars on the page |
| --- | --- | --- | --- |
| Harbor | javiermanzo/Harbor | Harbor is a library for making API requests in Swift | Active 8 days ago, 18 stars |
| Arboreal | KylianVermeulen/Arboreal | A tree-structured drag-and-drop library for iOS | Active 7 months ago, 0 stars |
| ArborEssence | YannisDC/ArborEssence | A lightweight tree parsing package in Swift with backtracking build in | Active over 1 year ago, 0 stars |

The page showed no further result pages. Harbor is a fuzzy match. Arboreal and ArborEssence are tree libraries with nearby names.

## Setapp

[https://setapp.com/search?query=arbor](https://setapp.com/search?query=arbor) returned HTTP 200. The saved HTML contained the word "arbor" only inside the search query (`search?query=arbor` and the sign-in `next` URL). The page is a client-rendered app, so an empty HTML body is not a full catalog proof.

These returned HTTP 404:

- [https://setapp.com/apps/arbor](https://setapp.com/apps/arbor)
- [https://setapp.com/apps/file-arbor](https://setapp.com/apps/file-arbor)

## Company and trademark record

[https://www.netscout.com/arbor](https://www.netscout.com/arbor) returned HTTP 200. The title was "Arbor DDoS Detector – Defend Against DDoS Attacks". Visible product names on that page included Arbor Sightline, Arbor Edge Defense (AED), Arbor Insight, Arbor Cloud, Arbor Threat Mitigation System (TMS), and Arbor DDoS protection services for enterprises and for service providers. This is network-security software, a different product from a file organizer. The bare word is still a long-standing product brand on that page.

USPTO TSDR, opened 2026-11-27: [https://tsdr.uspto.gov/statusview/sn90315337](https://tsdr.uspto.gov/statusview/sn90315337). The page says it was generated by TSDR on 2026-11-27 23:33:33 EST. Fields read from that page:

| Field | Value on the page |
| --- | --- |
| Mark | ARBOR |
| Mark literal elements | ARBOR |
| Mark drawing | 4 - STANDARD CHARACTER MARK. Standard characters, no claim to a font, size, or color. |
| Mark type | Trademark, Service Mark |
| US serial | 90315337 |
| Filed | Nov. 12, 2020 |
| US registration | 7507976 |
| Registered | Sep. 17, 2024 |
| Status | Registered. The registration date is used to determine when post-registration maintenance documents are due. |
| Status date | Sep. 17, 2024 |
| Register | Principal |
| Classes | 009 and 042, both Class Status ACTIVE |
| First use, and use in commerce | Feb. 01, 2001, for both classes |
| Owner | ARBOR NETWORKS, LLC, a Delaware limited liability company |
| Also on the page | Claimed ownership of US registrations 2825689, 4009662, 5192217, and others. Those other records were not opened. |

Class 009 goods on that page begin with computer hardware and software for network security, monitoring, and optimization, firewalls, and remote connection. They include this clause: "recorded and downloadable computer software for use in the safeguarding of digital files, including audio, video, text, binary, still images, graphics and multimedia files". The same class continues with more network-security software. Class 042 is computer and security services, including DDoS detection and mitigation.

That goods line is about safeguarding files inside a security product. It does not say "file organizer." This note does not conclude that a file organizer would infringe. It does record that the standard-character word ARBOR is registered for software in class 009, owned by Arbor Networks, LLC, with a goods phrase that mentions safeguarding digital files. That is enough to stop treating the bare word as an unused name for a Mac app.

## Alternatives

Eight names that fit a tree-based organizer. Each one was requested on 2026-11-27 at these URLs, with the name in lowercase:

- `https://api.github.com/search/repositories?q={name}+in:name&sort=stars&per_page=5`
- `https://api.github.com/users/{name}`
- `https://formulae.brew.sh/api/formula/{name}.json`
- `https://formulae.brew.sh/api/cask/{name}.json`
- `https://itunes.apple.com/search?term={name}&entity=macSoftware&limit=8`
- `https://itunes.apple.com/search?term={name}&entity=software&limit=8`

Homebrew core formula and cask returned HTTP 404 for every name in the table. Trademark records were not searched for these eight.

| Name | Fit | GitHub `in:name` | App Store search | What turned up |
| --- | --- | --- | --- | --- |
| Phellogen | The layer that makes cork bark | `total_count` 0 | mac 0, iOS 0 | No GitHub account `phellogen` (users API 404). Quietest of the eight in these checks. Still not a clearance. |
| Leafmold | Decayed leaves | `total_count` 0 | mac 1 result, title LeafLocus. iOS 6 results (leaf and tree games and identifiers); none titled Leafmold | GitHub user `leafmold` exists and has 0 public repositories. |
| Lenticel | A pore in bark | `total_count` 3. Highest is bilalhusain/mushroom-lenticel, 1 star. Exact repo avdi/lenticel, 0 stars, empty description | mac 0. iOS 1 result, Mycerra; the title does not contain Lenticel | GitHub user `Lenticel` has 1 public repository, course materials. |
| Alburnum | An older word for sapwood | `total_count` 2, both 0 stars: flaminramn/alburnumsite ("alburnum books sales") and flaminramn/alburnumsignsite. Neither repository is named exactly alburnum | mac 0. iOS 5 results; none titled Alburnum | GitHub user `alburnum` exists and has 0 public repositories. |
| Stipule | The small outgrowth at the base of a leaf stalk | `total_count` 4. Exact repo brettatoms/stipule, 2 stars: "Stipule - a web app for searching botanical garden accession records" | mac 0. iOS 1 result, RouteOne Document Capture | GitHub user `stipule` exists and has 0 public repositories. The exact-name repo is plants, not files. |
| Periderm | Outer bark tissue | `total_count` 8. Highest is Badgerliu/periderm_ATACSeq, 4 stars, a biology paper. Exact repo theNaspenGrove/Periderm, 0 stars | mac 0. iOS 8 results, skin and anatomy titles; none titled Periderm | No GitHub account `periderm` (users API 404). Prince-Japheth/periderm-action, 1 star, is a GitHub Action, not the exact name. |
| Ramulus | A small branch | `total_count` 9. Exact repo a-ahandani/ramulus, 2 stars. The returned description calls it a local-first Git GUI with a branch graph and editor-grade diffs. Also slzp6/ramulus, 0 stars, "Ramulus — Tree Pruning Simulator" | mac 0, iOS 0 | Several other exact-name repositories at 0 stars (a key-value store, an Etch-a-Sketch exercise, an Android tree-health app). GitHub user `ramulus` has 5 public repositories. Closest thing to a developer tool in this table. |
| Sapwood | The living outer wood | `total_count` 47. Highest is karirogg/SapwoodModel, 3 stars, a forestry model. Exact repo herehigher/sapwood, 1 star: "The autonomous coding loop with governance built in" | mac 0. iOS 8 results, wood and tree identifiers; none titled Sapwood | The string is common in forestry code. GitHub user `sapwood` has 11 public repositories. Noisier than Phellogen or Leafmold. |

## Checked and set aside

These were checked far enough to drop them from the proposal. They are not the eight.

| Name | Why it was set aside | Source opened 2026-11-27 |
| --- | --- | --- |
| Coppice | Mac App Store hit named exactly Coppice, seller Steven Troughton-Smith, Productivity. The API also returned an iOS app, Coppice AI. | [macSoftware search](https://itunes.apple.com/search?term=coppice&entity=macSoftware&limit=8). Listing URL in that response: [id6741889046](https://apps.apple.com/us/app/coppice/id6741889046?mt=12&uo=4). The App Store page itself was not opened. Homebrew formula and cask `coppice` returned 404. GitHub organization `coppice` exists with 0 public repositories. |
| Heartwood | Two Mac results: a game, "Heartwood: Grow a Pixel Tree", and a utility, "Heartwood backups + auto-mount" (RALL DIGITAL LLC). | [macSoftware search](https://itunes.apple.com/search?term=heartwood&entity=macSoftware&limit=8). Listing URLs in that response: [id6826566276](https://apps.apple.com/us/app/heartwood-grow-a-pixel-tree/id6826566276?uo=4) and [id6818390819](https://apps.apple.com/us/app/heartwood-backups-auto-mount/id6818390819?mt=12&uo=4). Homebrew 404. GitHub organization `heartwood` has 0 public repositories. |
| Understory | Mac app "Understory: Notes & Outliner" (Allen Ussher, Productivity). Several iOS apps also use the word. | [macSoftware search](https://itunes.apple.com/search?term=understory&entity=macSoftware&limit=8). Listing URL in that response: [id6796801720](https://apps.apple.com/us/app/understory-notes-outliner/id6796801720?mt=12&uo=4). Homebrew 404. |
| Cambium | Cambium Networks is a networking vendor. The iOS search returned "Cambium Networks Installer" (Cambium Networks LTD, Business) plus other Cambium titles. | [software search](https://itunes.apple.com/search?term=cambium&entity=software&limit=8). Mac search returned 0. Homebrew 404. GitHub organization `Cambium` has 0 public repositories. No `in:name` repository search was run. |
| Catkin | Catkin is the ROS build system, a developer tool. | [https://api.github.com/repos/ros/catkin](https://api.github.com/repos/ros/catkin): 339 stars, BSD-3-Clause, "A CMake-based build system that is used to build all packages in ROS." Organization repos include catkin/catkin_tools (169 stars) and catkin/catkin_simple (189). The iTunes searches did not put a title "Catkin" in the first 8 results. Homebrew 404. |
| Withe | GitHub `in:name` `total_count` 2314. The top results are wither and with, not a product named Withe. Too tangled to propose. | [search](https://api.github.com/search/repositories?q=withe+in:name&sort=stars&per_page=5). Highest was thedodd/wither, 349 stars. Mac iTunes results were "with" matches, including a game whose title contains "with". Homebrew 404. |
| Duramen | A software project already uses the exact name. | [search](https://api.github.com/search/repositories?q=duramen+in:name&sort=stars&per_page=5) `total_count` 12. SkillPanel/duramen, 49 stars, "Java persistent event bus". Mac iTunes resultCount 0. Homebrew 404. |

## SquaredAway, the decided name

Checked 2026-11-27, after `docs/CONTRACT.md` recorded the owner's decision that the product is SquaredAway. Same limits as the rest of this note: not a legal clearance, and a short search is not proof a name is free.

**Hard conflict.** A shipping product already uses "Squared Away" for organizing belongings. It is not a Mac file organizer. It is close enough, and public enough, that the bare name collides.

[https://squaredaway.ai/](https://squaredaway.ai/) returned a page titled "Squared Away — The AI Brain for Your Tools and Gear". The page describes an AI catalog of physical tools and gear (phone photos, locations, crews, trucks), with iOS, Android, and web, and monthly business prices of $29, $49, and $79. It links to [https://squaredaway.app](https://squaredaway.app). That second host was not opened.

The App Store page [Squared Away - Inventory Magic](https://apps.apple.com/us/app/squared-away-inventory-magic/id6754826716) was opened the same day. Seller CodeKiwi Limited. Category Productivity. Subtitle "Smart Asset & Inventory mgmt". The top of the page says "Designed for iPad. Not verified for macOS." The compatibility block also lists iPhone, iPad, Mac ("Requires macOS 12.0 or later and a Mac with Apple M1 chip or later"), and Apple Vision. Version history on the page includes "Rebranded as Squared Away from SQRD Away" under 1.1 (Jan 12) and version 1.2.1 (Aug 26). The page does not put a year on those version lines. The privacy section names the developer "Squared Away".

iTunes Search API, same day:

- [macSoftware, term squaredaway, limit 15](https://itunes.apple.com/search?term=squaredaway&entity=macSoftware&limit=15) returned `resultCount` 0.
- [software, term squaredaway, limit 15](https://itunes.apple.com/search?term=squaredaway&entity=software&limit=15) returned `resultCount` 7. The hit whose title contains the name is "Squared Away - Inventory Magic", CodeKiwi Limited, Productivity. Listing URL in that response: the App Store page above.
- [software, term squared-away, limit 15](https://itunes.apple.com/search?term=squared-away&entity=software&limit=15) returned `resultCount` 13. Titles in that response include "Squared Away - Inventory Magic", "Squared Away AI" (Squared Away Technologies LLC, Education, [id6755099556](https://apps.apple.com/us/app/squared-away-ai/id6755099556?uo=4)), "Square Away" (Square Away LLC, Business, [id6822764204](https://apps.apple.com/us/app/square-away/id6822764204?uo=4)), and "Square Away - Perfect Polygons" (a game). The App Store pages for those three were not opened. [macSoftware for squared-away](https://itunes.apple.com/search?term=squared-away&entity=macSoftware&limit=15) returned `resultCount` 0.

GitHub, same day:

- [https://api.github.com/users/squaredaway](https://api.github.com/users/squaredaway) returned 200. Login `SquaredAway`, type Organization, 0 public repositories, [https://github.com/SquaredAway](https://github.com/SquaredAway).
- [https://api.github.com/users/squared-away](https://api.github.com/users/squared-away) returned 200. Login `Squared-Away`, type Organization, 0 public repositories.
- [Repository search `squaredaway in:name`](https://api.github.com/search/repositories?q=squaredaway+in:name&sort=stars&per_page=8) returned `total_count` 13. The first page is eight repositories at 0 stars. Exact-name examples in that response: Snow-Drifter/SquaredAway (empty description), AndrewKasper/SquaredAway ("Drive program for Squared Away Robot"), ATaylorEmmons/SquaredAway ("A game in WPF"), AndreasWagner-ux/SquaredAway (a World of Warcraft reminder addon), daveaingram/SquaredAway ("A simple pygame platformer"). None of those descriptions is a file organizer.

Homebrew core, same day, all HTTP 404:

- [formula squaredaway](https://formulae.brew.sh/api/formula/squaredaway.json)
- [cask squaredaway](https://formulae.brew.sh/api/cask/squaredaway.json)
- [formula squared-away](https://formulae.brew.sh/api/formula/squared-away.json)
- [cask squared-away](https://formulae.brew.sh/api/cask/squared-away.json)

No trademark search was run for SquaredAway. Swift Package Index and Setapp were not checked for this name.

## SquaredAway Files, the updated name

Checked 2026-11-28, after `docs/CONTRACT.md` recorded the owner's decision that the product is SquaredAway Files (two words, then the slug `squaredaway-files`). The bare name stays the hard conflict in the section above. That is why the qualifier exists. This pass asks whether the full name, or that slug, already belongs to something else. Same limits as the rest of this note: not a legal clearance, and a short search is not proof a name is free.

**No exact-name hit on the sources opened.** No result is titled SquaredAway Files. No public GitHub user, organization, or repository in these queries uses the slug, and Homebrew core has no formula or cask by either spelling. The nearby product is unchanged: the Squared Away inventory app already recorded above. This pass does not clear that collision, and it does not clear the new string.

GitHub, 2026-11-28:

- [https://api.github.com/users/squaredaway-files](https://api.github.com/users/squaredaway-files) returned HTTP 404, message Not Found.
- [https://api.github.com/users/squaredawayfiles](https://api.github.com/users/squaredawayfiles) returned HTTP 404, message Not Found.
- [https://api.github.com/orgs/squaredaway-files](https://api.github.com/orgs/squaredaway-files) returned HTTP 404, message Not Found.
- [Repository search `squaredaway-files in:name`](https://api.github.com/search/repositories?q=squaredaway-files+in:name&per_page=5) returned `total_count` 0, `incomplete_results` false.
- [Repository search `squaredawayfiles in:name`](https://api.github.com/search/repositories?q=squaredawayfiles+in:name&per_page=5) returned `total_count` 0, `incomplete_results` false.
- [Repository search `"SquaredAway Files"`](https://api.github.com/search/repositories?q=%22SquaredAway%20Files%22&per_page=5) (the default search fields, not limited to the repository name) returned `total_count` 0, `incomplete_results` false.

Homebrew core, same day, all HTTP 404. A 404 on a letter-directory raw path is that URL, not every path Homebrew might use. Third-party taps were not scanned.

- [formula squaredaway-files](https://formulae.brew.sh/api/formula/squaredaway-files.json)
- [cask squaredaway-files](https://formulae.brew.sh/api/cask/squaredaway-files.json)
- [formula squaredawayfiles](https://formulae.brew.sh/api/formula/squaredawayfiles.json)
- [cask squaredawayfiles](https://formulae.brew.sh/api/cask/squaredawayfiles.json)
- [raw Formula/s/squaredaway-files.rb](https://raw.githubusercontent.com/Homebrew/homebrew-core/master/Formula/s/squaredaway-files.rb)
- [raw Casks/s/squaredaway-files.rb](https://raw.githubusercontent.com/Homebrew/homebrew-cask/master/Casks/s/squaredaway-files.rb)

iTunes Search API, same day. None of the titles is SquaredAway Files. A result that matched because the query contains "file" is not a name match. The listing pages were not opened.

- [macSoftware, term squaredaway-files, limit 10](https://itunes.apple.com/search?term=squaredaway-files&entity=macSoftware&limit=10) returned `resultCount` 4. Titles: FileBot (Point Planck Limited), SmartZipper Viewer, TextFileCutter, File Room: Photo Evidence Lab.
- [macSoftware, term squaredaway files, limit 10](https://itunes.apple.com/search?term=squaredaway%20files&entity=macSoftware&limit=10) returned `resultCount` 6. Titles: FileBot, HighTop Files (Ryan Hanson), Cosmos - AI Files Assistant, Offline Files, SmartZipper Viewer, Big Mean Folder Machine 2 (Frank Reiff).
- [software, term squaredaway files, limit 15](https://itunes.apple.com/search?term=squaredaway%20files&entity=software&limit=15) returned `resultCount` 12. Titles: Documents Pro, Download & Edit; Documents (Office Docs); WinZip: #1 zip & unzip tool; Content - Workspace ONE; Docs PDF Opener Zip Files compress & unzip Rar new; IZArc; RAR Opener; Rar Sharp; Extended File Info; ZArchiver - Zip UnZip; zip unzip 7z rar dzip extract; Wiler File Manager.
- [software, term squaredaway-files, limit 10](https://itunes.apple.com/search?term=squaredaway-files&entity=software&limit=10) returned `resultCount` 8. Titles: Extended File Info, uniFile, FoxZip:Zip and RAR Tool, BoardMob, Zip File - Extractor & Viewer, unzip + zip & send, FilePeek Markdown Viewer, Clarity Vault.

No trademark search, Swift Package Index search, or Setapp check was run for SquaredAway Files or `squaredaway-files`.

## What these checks do not show

- They are not a legal clearance. One US registration was opened. The other registration numbers listed on that TSDR page were not opened. No foreign register was searched. The eight alternatives were not run through TSDR.
- iTunes Search is a ranked query, limit 25 for Arbor and limit 8 for the other names. It is not the whole App Store.
- The Setapp search HTML is client-rendered. The two direct app URLs returned 404. That is not a full Setapp catalog.
- Homebrew coverage is the core formula API, the core cask API, the core raw paths for `arbor`, and the penso tap files that were opened. Other taps can still contain a formula.
- GitHub `in:name` matches a string inside a repository name. `total_count` 0 means that query returned no public repositories. It does not mean the word is unused on GitHub issues, organizations with no repos, or private repositories. A user account with the name can still exist, and several do.
- A SourceForge URL for a project slug `file-arbor` returned HTTP 403, so it is not used as a source.
- The SquaredAway Files string and the slug `squaredaway-files` were not run through TSDR, the Swift Package Index, or Setapp. Homebrew for that string is the four core API URLs and the two raw letter-directory paths listed in that section.
- No account was created, no name was registered, and nothing here was published.
