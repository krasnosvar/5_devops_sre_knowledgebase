# Agent Rules & Conventions

## Language & Anonymity
- Explanations in Russian.
- Code, comments, identifiers, commands, and interview phrases in English.
- Public repository: NO personal data, real emails, or company names.
- Context for examples: AWS and Kubernetes with mock/example identifiers.

## Topic Folder Template
Standard leaf structure under `<section>/<NN_topic>/`:
- `01_theory/` — theory and internal mechanisms.
- `02_examples/` — runnable configs and manifests.
- `03_exercises/` — practical exercises (uncommented files for reading).
- `04_exercises_answers/` — solutions and line-by-line explanations.
- `05_syntax_reading/` — interview syntax reference and reading practice.
- `README.md` — navigation, prerequisites, file list.

## Modification Policy
- Do not delete or rewrite existing content unless the owner explicitly
  decides so; by default only add new files and append links to topic
  READMEs.
- Keep prose hard-wrapped strictly at 70–80 characters per line.

## Tool Validation
- Validate every configuration with real tools before committing:
  `helm lint`, `helm template`, `terraform validate`, `tofu validate`,
  `yamllint`, `ansible-lint`, `promtool`, `hadolint`, `gitlab-ci-local`.
- If a tool is unavailable locally, use Docker or declare it explicitly.

## Interview & Quiz Mode
- Unlabeled, uncommented reading snippets live in `03_exercises/`.
- Quiz protocol for interactive interview drills: see `.agents/quiz.md`.

## No em/en dashes

No em dashes (—) or en dashes (–) anywhere: use a plain hyphen "-",
a comma, a period, or a new sentence instead.
