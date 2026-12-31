data "aws_iam_policy_document" "assume" {
  for_each = toset(["states.amazonaws.com", "cloudformation.amazonaws.com"])
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = [each.key]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account]
    }
  }
}

# Nothing an environment runs can ever do more than write its own logs
resource "aws_iam_policy" "boundary" {
  name = "${var.name}-boundary"
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${local.logs}:*" }]
  })
}

# --- CloudFormation creates resources, only under the environment prefix -------

resource "aws_iam_role" "cloudformation" {
  name               = "${var.name}-cloudformation"
  assume_role_policy = data.aws_iam_policy_document.assume["cloudformation.amazonaws.com"].json
}

data "aws_iam_policy_document" "cloudformation" {
  statement {
    actions   = ["lambda:*"]
    resources = ["${local.arn}:lambda:${var.region}:${local.account}:function:${local.env}"]
  }
  statement {
    actions   = ["logs:*"]
    resources = [local.logs, "${local.logs}:*"]
  }
  statement {
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }
  statement {
    sid       = "CreateRolesOnlyWithTheBoundary"
    actions   = ["iam:CreateRole", "iam:PutRolePolicy", "iam:DeleteRolePolicy"]
    resources = ["${local.arn}:iam::${local.account}:role/${local.env}"]
    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.boundary.arn]
    }
  }
  statement {
    actions   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:DeleteRole", "iam:TagRole", "iam:UntagRole"]
    resources = ["${local.arn}:iam::${local.account}:role/${local.env}"]
  }
  statement {
    actions   = ["iam:PassRole"]
    resources = ["${local.arn}:iam::${local.account}:role/${local.env}"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "cloudformation" {
  name   = "environments"
  role   = aws_iam_role.cloudformation.id
  policy = data.aws_iam_policy_document.cloudformation.json
}

# --- Step Functions drives CloudFormation ------------------------------------

resource "aws_iam_role" "states" {
  name               = "${var.name}-states"
  assume_role_policy = data.aws_iam_policy_document.assume["states.amazonaws.com"].json
}

data "aws_iam_policy_document" "states" {
  statement {
    actions   = ["cloudformation:CreateStack", "cloudformation:UpdateStack", "cloudformation:DeleteStack", "cloudformation:DescribeStacks"]
    resources = [local.stacks]
  }
  statement {
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.cloudformation.arn]
  }
}

resource "aws_iam_role_policy" "states" {
  name   = "stacks"
  role   = aws_iam_role.states.id
  policy = data.aws_iam_policy_document.states.json
}

# --- GitHub Actions may start and stop runs, nothing else --------------------

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

data "aws_iam_policy_document" "github_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = var.github_subjects
    }
  }
}

resource "aws_iam_role" "github" {
  name               = "${var.name}-github"
  assume_role_policy = data.aws_iam_policy_document.github_assume.json
}

data "aws_iam_policy_document" "github" {
  statement {
    actions   = ["states:StartExecution", "states:ListExecutions"]
    resources = [aws_sfn_state_machine.lifecycle.arn]
  }
  statement {
    actions   = ["states:StopExecution"]
    resources = ["${local.arn}:states:${var.region}:${local.account}:execution:${var.name}:*"]
  }
  statement {
    actions   = ["cloudformation:DescribeStacks"]
    resources = [local.stacks]
  }
}

resource "aws_iam_role_policy" "github" {
  name   = "environments"
  role   = aws_iam_role.github.id
  policy = data.aws_iam_policy_document.github.json
}
