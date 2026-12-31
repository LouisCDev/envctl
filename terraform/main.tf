variable "name" {
  type    = string
  default = "envctl"
}

variable "region" {
  type    = string
  default = "us-east-2"
}

variable "github_subjects" {
  description = "GitHub OIDC subjects allowed to create and delete environments"
  type        = list(string)
}

variable "create_oidc_provider" {
  description = "Set true in an account that has no GitHub OIDC provider yet"
  type        = bool
  default     = false
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account = data.aws_caller_identity.current.account_id
  arn     = "arn:${data.aws_partition.current.partition}"
  env     = "${var.name}-env-*"
  stacks  = "${local.arn}:cloudformation:${var.region}:${local.account}:stack/${local.env}/*"
  logs    = "${local.arn}:logs:${var.region}:${local.account}:log-group:/aws/lambda/${local.env}"

  describe = {
    Type       = "Task"
    Resource   = "arn:aws:states:::aws-sdk:cloudformation:describeStacks"
    Parameters = { "StackName.$" = "$.stack" }
  }
  stack_args = {
    "StackName.$" = "$.stack"
    TemplateBody  = file("${path.module}/../templates/environment.yaml")
    RoleARN       = aws_iam_role.cloudformation.arn
    Capabilities  = ["CAPABILITY_NAMED_IAM"]
    Parameters = [
      { ParameterKey = "Code", "ParameterValue.$" = "$.code" },
      { ParameterKey = "Commit", "ParameterValue.$" = "$.commit" },
      { ParameterKey = "Boundary", "ParameterValue.$" = "$.boundary" },
    ]
  }
}

# The whole environment lifecycle: create or update, wait out the TTL, delete.
resource "aws_sfn_state_machine" "lifecycle" {
  name     = var.name
  role_arn = aws_iam_role.states.arn

  definition = jsonencode({
    StartAt = "Action"
    States = {
      Action = {
        Type    = "Choice"
        Choices = [{ Variable = "$.action", StringEquals = "down", Next = "Delete" }]
        Default = "Exists"
      }
      Exists = merge(local.describe, {
        ResultSelector = { "value.$" = "$.Stacks[0].StackStatus" }
        ResultPath     = "$.status"
        Catch          = [{ ErrorEquals = ["States.ALL"], ResultPath = null, Next = "Create" }]
        Next           = "Busy"
      })
      Busy = {
        Type    = "Choice"
        Choices = [{ Variable = "$.status.value", StringMatches = "*IN_PROGRESS", Next = "Settle" }]
        Default = "Update"
      }
      Settle = { Type = "Wait", Seconds = 10, Next = "Exists" }
      Create = {
        Type       = "Task"
        Resource   = "arn:aws:states:::aws-sdk:cloudformation:createStack"
        Parameters = merge(local.stack_args, { OnFailure = "DELETE" })
        ResultPath = null
        Next       = "Pause"
      }
      Update = {
        Type       = "Task"
        Resource   = "arn:aws:states:::aws-sdk:cloudformation:updateStack"
        Parameters = local.stack_args
        ResultPath = null
        # "No updates are to be performed" still needs its expiry timer
        Catch = [{ ErrorEquals = ["States.ALL"], ResultPath = null, Next = "Expire" }]
        Next  = "Pause"
      }
      Pause = { Type = "Wait", Seconds = 10, Next = "Status" }
      Status = merge(local.describe, {
        ResultSelector = { "value.$" = "$.Stacks[0].StackStatus" }
        ResultPath     = "$.status"
        Catch          = [{ ErrorEquals = ["States.ALL"], ResultPath = null, Next = "Delete" }]
        Next           = "Ready"
      })
      Ready = {
        Type = "Choice"
        Choices = [
          { Variable = "$.status.value", StringEquals = "CREATE_COMPLETE", Next = "Expire" },
          { Variable = "$.status.value", StringMatches = "UPDATE*COMPLETE", Next = "Expire" },
          { Variable = "$.status.value", StringMatches = "*IN_PROGRESS", Next = "Pause" },
        ]
        Default = "Delete"
      }
      Expire = { Type = "Wait", SecondsPath = "$.ttlSeconds", Next = "Delete" }
      Delete = {
        Type       = "Task"
        Resource   = "arn:aws:states:::aws-sdk:cloudformation:deleteStack"
        Parameters = { "StackName.$" = "$.stack", RoleARN = aws_iam_role.cloudformation.arn }
        End        = true
      }
    }
  })
}

output "state_machine_arn" {
  value = aws_sfn_state_machine.lifecycle.arn
}

output "boundary_arn" {
  value = aws_iam_policy.boundary.arn
}

output "github_role_arn" {
  value = aws_iam_role.github.arn
}
