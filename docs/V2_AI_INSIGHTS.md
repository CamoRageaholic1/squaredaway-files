DRAFT, VERSION 2, NOT IN VERSION 1. NOT FOR POSTING.

This is a design note for a later version. Version 1 does not include it. Nothing in this file is a reason to change the engine, the app, or the tests. For this checkout the contract still says the app is offline and has no network code. The owner's request is recorded in `docs/SPEC.md` under Later features. His condition, from the status board, is a working product first.

## What was asked

The user would supply their own key for Anthropic, OpenAI, or Gemini, or point the app at a local model. The model would help find temporary and stale files and suggest what can be removed and what cannot, using how the files are used (workload) and logs. "Workload" and "logs" are not defined yet. See the open questions.

## Guard rails

These are the chief's rails, for the owner to confirm. This note does not add any.

- Off by default, and opt-in. A local model is the first-class path. A cloud provider is optional.
- The model suggests only. It does not move, rename, tag, or trash anything.
- Every suggestion that the user keeps becomes an ordinary plan. That plan uses the same preview, the same apply, and the same undo as any other run. Removal is Move to Trash. Nothing is deleted. Nothing is overwritten.
- From the folders the user has already added, the fields that may be sent are the name, the size, the dates, and the kind. File contents are not sent unless the owner later adds a separate explicit choice. That choice is not in this note.
- Keys live in the macOS Keychain. They are not written into the journal, a rule file, or a log.
- All network code sits in one module of its own. The version 1 core, and an app build without that module, stay free of network code so the existing check still holds.

## What it would see

Only folders the user has already added, and only while the feature is on.

For each item: its name, its size, its dates, and its kind (file, folder, or package). That is the list in the spec. The model does not get a path outside those folders, and it does not get the operation journal.

Workload and logs are not collected. They have no meaning in the product until the owner says what they are and which files they are.

## What it must never send

- The contents of a file, a partial read, or a hash of those contents, unless a separate choice exists and the user has turned it on for that run.
- The API key, any other Keychain item, or the app's support folder.
- A path the user did not add.
- The operation journal.
- An instruction that would let the model call the Trash, rename a file, or write a file. The model has no such call.

A local model stays on the Mac. Its address is one the user typed. No key is sent to it. A cloud call happens only after the user has opted in, chosen that provider, and stored a key. The request body is the allowed fields and the question, nothing else.

## How a suggestion becomes a plan

The model returns items it was shown. Each item is either "leave" or "trash", plus a short reason in plain text. The app drops anything that is not one of those paths.

"Leave" adds nothing to the plan. "Trash" becomes one Move to Trash step in an ordinary plan, built by the same planner as a manual action. The user sees the usual preview, including anything the preview will not promise. Apply runs only after that preview. Undo is the usual undo. If the user closes the sheet, nothing is written to their folders.

A reason from the model is a label on the suggestion. It is not a promise, and it does not override a safety check. A suggestion that names a protected path, a package's inside, or a file that is no longer the one that was listed is refused by the same checks as any other plan.

## Providers

Cloud, each with the user's own key: Anthropic, OpenAI, Gemini. No other cloud provider is in the request.

Local, named in the assignment: Ollama and LM Studio. The user points the app at the one they run. This note does not pick a model name, a port, or a default address.

This note did not call any provider.

## Open questions for the owner

- What "workload" means, and where that information lives.
- Which logs, and whether they sit inside a folder the user added. Until that is answered, logs are out.
- Whether a cloud provider may be used while a local model is set, or only when the user says there is no local model.
- Whether the separate choice to send file contents should exist at all.
- Whether a suggestion may propose a rename or a tag, or only "leave" and "trash".

## What this note does not do

It does not add a setting, a screen, or a dependency. It does not change version 1. It is not a release note and not a commitment to build the feature.
