# Second review of additional findings

Keep the schema-1 queue and its private key unchanged. Pass each verified case and the
frozen supplied IDs to `replay_novelty.targets`. Review every returned ID, including
ones without a suggested link. The queue's check_novelty flag only helps prioritize.
Inspect the entire reference pool for that case. Keep composites as suggestions.
Never show the key, prior assessments of these rows or version labels to reviewers.

For each target record a decision, novelty, peers and a nonempty rationale. Use
supported, unsupported or not_reviewed for evidence support. Use format alone for
a malformed Replay item. Assess novelty separately, including for format checks.

- **duplicate** repeats a risk, even if it drops some closure conditions.
- **overlap** adds material scope or an independently useful remedy. Name the addition.
- **new** describes a distinct risk after comparison. Supply an empty peer list.
- **unclear** leaves novelty open when evidence is insufficient. Peers are optional.

For duplicate and overlap cite at least one reference. Each peer is the opaque case
code followed by a slash and the local finding ID. A peer may contribute to multiple
answers. Count the target once. Pass the answers keyed by Replay finding ID to
`replay_novelty.validate(code, case, supplied, answers)`. Keep the returned format
counts separate from support and novelty. None of these rows increases the number
of eligible references.
