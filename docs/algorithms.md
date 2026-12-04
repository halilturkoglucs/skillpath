# Algorithms and their cost

The core of SkillPath is pure functions over an in-memory skill tree:
gap analysis, plan building and progress. This note lists what each one
costs, what changed after a review, and what is left to improve.

Symbols: **S** skills in the catalog, **h** tree height (about log₁₀ S,
since a parent has about ten children), **a** aliases per skill, **P**
skills in the learner's profile, **T** goal targets, **G** gaps, **k**
path steps. Elixir maps are hash array mapped tries, so a lookup is
O(log₃₂ n): effectively constant for these sizes.

## The data structure

`SkillPath.Catalog.Tree` holds the catalog as three maps built once per
request: id → skill, parent id → sorted child ids, and since the review,
id → depth and id → root. The `parent_id` tree from `skills.json` is used
as a tree, not a general graph: every skill has at most one parent, so
walking up is a path, never a search. Walks keep a `seen` set, so a
malformed parent loop ends instead of hanging.

| Operation | Cost |
|---|---|
| `Tree.new/1` | O(S log S) to group and sort children, plus O(S·h) to store each skill's depth and root |
| `fetch/2`, `children/2`, `depth/2`, `root/2` | O(1) map lookups |
| `ancestors/2` | O(h) |
| `siblings/2` | O(children of the parent) |
| `descendants/2` | O(size of the subtree), each node visited once |

## Gap analysis (`SkillPath.Planning.Gaps`)

| Step | Cost |
|---|---|
| Known levels: profile, home stacks, levels implied up the tree | O((P + home skills) · h) |
| Prerequisites: foundational ancestors of each target | O(T · h) |
| Compare each target with the known level | O(T) |
| Transfer source: best-known sibling per gap | O(G · siblings) |
| `grouped/2`: group by branch root, sort by depth | O(G log G) |
| `status/2` for one skill | O(1) |
| `context/3`: chain up plus subtree below one skill | O(h + subtree) |

So a full analysis is O((P + T) · h + G log G): near-linear in the input.

## Plans (`SkillPath.Planning.Builder`)

Each strategy sorts the gaps by depth in the tree, so parents come before
children, then groups and orders them: O(G log G) per strategy, three
strategies. Depth is now a lookup, so a sort key costs O(1) instead of
O(h).

## Matching names to skills (`SkillPath.Catalog`)

Free text (a CV, an LLM answer, the add-skill box) has to become catalog
skills.

| Function | Cost | Used for |
|---|---|---|
| `match_name/2` | O(S·a) per name | one name typed by the learner |
| `name_index/1`, then `lookup/2` | O(S·a) once, then O(1) per name | many names: AI answers, onboarding drafts |
| `search/3` | O(S·a·q + R log R) per query (q the query length, R the matches) | the search-as-you-type box |

## What changed in the review

Measured with `mix test.load` (best of three runs, Apple-silicon laptop,
one machine, so treat the numbers as indicative):

| Change | Before | After | Measured |
|---|---|---|---|
| `Gaps.status/2` looked up gaps and met targets by scanning both lists | O(G + T) per call; the Gaps tab calls it for every skill in a context panel | O(1): `Result.by_skill` map built once in `compute/4` | covered by the 10k-skill scenario below |
| Tree depth and branch root were walks up the tree | O(h) per call, called in every sort key | O(1): stored when the tree is built | analysis and 3 plans: 16 ms at 5k skills, 33 ms at 10k (linear) |
| AI answers matched each name by scanning the catalog | O(S·a) per name | O(1) per name with a name index | 10,000 lookups in 9 ms; 500 scans took 27 ms (about 60× slower per name) |
| Seed order built the queue with `rest ++ children` | O(n²): each step copied the whole queue | O(n): children go in front, depth first | 20k-skill tree: 208 ms before, 2 ms after (single run) |

## Left to improve, if the catalog grows

- **Search as you type** scans every name per keystroke. At the kit's
  size (about 120 skills) this is microseconds. Past tens of thousands of
  skills, a prefix trie or a sorted name list with binary search would
  make prefix matches O(q + R); substring matches would need an n-gram
  index or the database's full-text search.
- **The tree is rebuilt per request** from the database (O(S log S)). It
  could live in `:persistent_term`, rebuilt only when a custom skill is
  added, making every request skip the build.
- **Prerequisites** are found from a single parent chain. If skills ever
  get several parents (a real DAG), the walk-up becomes a graph search,
  and plan order needs a topological sort (Kahn's algorithm, O(S + E))
  instead of sorting by depth.
