# Architecture

```mermaid
stateDiagram-v2
  [*] --> Action
  Action --> Delete: down
  Action --> Exists: up
  Exists --> Create: no stack
  Exists --> Update: stack found
  Exists --> Exists: change in progress
  Create --> Status
  Update --> Status
  Status --> Status: in progress
  Status --> Expire: ready
  Status --> Delete: failed
  Expire --> Delete: TTL elapsed
  Delete --> [*]
```

## Decisions

| Decision | Reason | Cost of the choice |
| --- | --- | --- |
| Step Functions calls CloudFormation directly | No orchestration Lambda to write, patch or grant permissions to | The definition is more verbose than code |
| One execution per environment holds the timer | Expiry needs no scheduler, database or cleanup job | A new deploy must stop the old execution first |
| CloudFormation stacks, not imperative API calls | Creation is atomic and deletion removes everything | Slower than calling Lambda directly |
| Permissions boundary on created roles | A pull request cannot grant itself more access through the app | Apps needing other services require a boundary change |
| Pull requests from the same repository only | Previewed code runs in the AWS account | Outside contributors get no preview |

## Failure handling

A failed create removes its own stack. A failed status check or stack leads to deletion. If an execution is stopped by hand before its timer fires, the stack remains: run `envctl down <name>`.
