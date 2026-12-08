# Repository instructions

## GitHub Actions workflows

- Start each new workflow with a short comment that explains what it does and how it is triggered or called. Update that comment when the workflow changes purpose or entry point.
- When adding or changing a consequential workflow decision, put a comment next to the line or block that enforces it. Explain why it exists, especially for authorization, credential scope, ref selection, scheduling, retries, and handoffs between jobs. Skip comments that merely restate the YAML.
- Keep comments on those decisions accurate when changing a workflow. Apply the same convention to workflow templates copied into project repositories.

## Publishing diagrams

Rounded rectangles denote actors or initial events. Groups denote repositories or
workflows. Rectangular boxes denote jobs; separate alternative job names with
slashes. Wrap workflow and job names in `<code>`. Cylinders denote stored records
or artifacts. Put only the job name (or slash-separated alternatives) on the first
line of a job box. Describe its work on the lines below. Number arrows in execution
order and label the interaction between their endpoints: a trigger, transfer,
status update, or dependency. Keep work performed within a job inside its box.
Declare nodes in approximate execution order within each group so the renderer can
place otherwise unconstrained nodes in reading order (left to right, then top to bottom).
Show both pushes (events, uploads) and pulls (downloads by the consumer).
Use a single grid for the handoff. Put triggers and the project on the top row,
each artifact below its producing job, and hibernate/.github across the bottom.
Place the deployment record above the handler jobs inside hibernate/.github.
Read the project jobs left to right and the handler jobs right to left, so the
request artifact feeds verification on the same side. Show each stored item once.
