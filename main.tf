# Projeto 5 — CRUD serverless com Lambda (Node.js 20) e DynamoDB
#
# O que este projeto cria na AWS:
#   - Uma tabela DynamoDB (PAY_PER_REQUEST) para as ordens de serviço
#   - Uma função Lambda em Node.js 20 com o CRUD completo de "tasks":
#       POST   /tasks        cria uma ordem de serviço
#       GET    /tasks        lista todas
#       GET    /tasks/{id}   busca uma
#       PUT    /tasks/{id}   atualiza (título, responsável, conclusão)
#       DELETE /tasks/{id}   remove
#   - Uma API HTTP (API Gateway v2) expondo essas rotas
#   - Uma IAM Role de menor privilégio: só logs + acesso à tabela do projeto
#
# Boas práticas do workshop serverless aplicadas no código (src/index.js):
# cliente do DynamoDB criado FORA do handler, nenhuma credencial no código,
# timeout e memória definidos explicitamente.
#
# Pré-requisitos: AWS CLI configurado (aws configure) e Terraform instalado.
# Uso:
#   terraform init
#   terraform plan
#   terraform apply
#   terraform destroy   # para remover tudo e não gerar custos

terraform {
  required_version = ">= 1.2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto    = var.project_name
      Ambiente   = "workshop"
      Gerenciado = "Terraform"
    }
  }
}

# --- Pacote da Lambda ---

data "archive_file" "lambda" {
  type        = "zip"
  source_dir  = "${path.module}/src"
  output_path = "${path.module}/lambda_function.zip"
}

# --- Banco de dados (DynamoDB) ---

resource "aws_dynamodb_table" "tasks" {
  #checkov:skip=CKV_AWS_119: A tabela usa a criptografia padrão da AWS (chave pertencente à AWS); CMK gerenciada pelo cliente é recomendada para dados sensíveis em produção, não para este laboratório.
  name         = "${var.project_name}-tasks"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  # Recuperação point-in-time: backup contínuo de 35 dias
  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled = true
  }

  tags = {
    Name = "${var.project_name}-tasks"
  }
}

# --- IAM Role da Lambda (menor privilégio) ---

resource "aws_iam_role" "lambda" {
  name = "${var.project_name}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-lambda-role"
  }
}

# Logs no CloudWatch (política gerenciada básica de execução)
resource "aws_iam_role_policy_attachment" "lambda_logs" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# Acesso SOMENTE à tabela deste projeto, SOMENTE nas ações do CRUD
resource "aws_iam_role_policy" "lambda_dynamodb" {
  name = "${var.project_name}-lambda-dynamodb"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CrudNaTabelaDoProjeto"
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Scan"
        ]
        Resource = aws_dynamodb_table.tasks.arn
      }
    ]
  })
}

# Grupo de logs com retenção curta (laboratório: não acumular custo)
resource "aws_cloudwatch_log_group" "lambda" {
  #checkov:skip=CKV_AWS_158: Logs da Lambda do laboratório sem criptografia com CMK; o conteúdo é apenas log de execução, sem dados sensíveis.
  #checkov:skip=CKV_AWS_338: Retenção de 14 dias é intencional no laboratório para não acumular custo; em produção, avaliar retenção maior.
  name              = "/aws/lambda/${var.project_name}-crud"
  retention_in_days = 14

  tags = {
    Name = "${var.project_name}-lambda-logs"
  }
}

# --- Função Lambda ---

resource "aws_lambda_function" "crud" {
  #checkov:skip=CKV_AWS_50: X-Ray tracing fora do escopo do workshop; os logs do CloudWatch bastam para a demonstração.
  #checkov:skip=CKV_AWS_116: Fila de dead letter fora do escopo do workshop; a API é síncrona e o erro volta ao cliente como HTTP 500.
  #checkov:skip=CKV_AWS_117: A Lambda não fica em VPC porque só acessa endpoints públicos da AWS (DynamoDB); VPC só adicionaria latência e custo de NAT neste caso.
  #checkov:skip=CKV_AWS_173: A única variável de ambiente é o NOME da tabela (não é segredo); criptografia com CMK não se aplica.
  #checkov:skip=CKV_AWS_272: Assinatura de código (AWS Signer) é recurso de ambientes regulados; fora do escopo do laboratório, onde o pacote é gerado pelo próprio Terraform.
  function_name = "${var.project_name}-crud"
  description   = "CRUD de ordens de servico (tasks) com DynamoDB"
  role          = aws_iam_role.lambda.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"

  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256

  timeout                        = 10
  memory_size                    = 256
  reserved_concurrent_executions = 10

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.tasks.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda]

  tags = {
    Name = "${var.project_name}-crud"
  }
}

# --- API Gateway (HTTP API) ---

resource "aws_apigatewayv2_api" "http" {
  name          = "${var.project_name}-api"
  description   = "API HTTP de ordens de servico (tasks)"
  protocol_type = "HTTP"

  tags = {
    Name = "${var.project_name}-api"
  }
}

resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.crud.invoke_arn
  payload_format_version = "2.0"
}

# Grupo de logs dos acessos à API (quem chamou, quando, status HTTP)
resource "aws_cloudwatch_log_group" "api" {
  #checkov:skip=CKV_AWS_158: Logs de acesso da API do laboratório sem criptografia com CMK; o conteúdo é metadado de requisição, sem dados sensíveis.
  #checkov:skip=CKV_AWS_338: Retenção de 14 dias é intencional no laboratório para não acumular custo; em produção, avaliar retenção maior.
  name              = "/aws/apigateway/${var.project_name}-api"
  retention_in_days = 14

  tags = {
    Name = "${var.project_name}-api-logs"
  }
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  name        = "$default"
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api.arn
    format = jsonencode({
      requestId    = "$context.requestId"
      ip           = "$context.identity.sourceIp"
      requestTime  = "$context.requestTime"
      httpMethod   = "$context.httpMethod"
      routeKey     = "$context.routeKey"
      status       = "$context.status"
      responseTime = "$context.responseLatency"
    })
  }

  tags = {
    Name = "${var.project_name}-stage-default"
  }
}

resource "aws_apigatewayv2_route" "criar_task" {
  #checkov:skip=CKV_AWS_309: API didática do laboratório, aberta para os testes com curl; a evolução para produção é o autorizador JWT (Cognito), documentada no README.
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "POST /tasks"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "listar_tasks" {
  #checkov:skip=CKV_AWS_309: API didática do laboratório, aberta para os testes com curl; a evolução para produção é o autorizador JWT (Cognito), documentada no README.
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "GET /tasks"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "buscar_task" {
  #checkov:skip=CKV_AWS_309: API didática do laboratório, aberta para os testes com curl; a evolução para produção é o autorizador JWT (Cognito), documentada no README.
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "GET /tasks/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "atualizar_task" {
  #checkov:skip=CKV_AWS_309: API didática do laboratório, aberta para os testes com curl; a evolução para produção é o autorizador JWT (Cognito), documentada no README.
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "PUT /tasks/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "remover_task" {
  #checkov:skip=CKV_AWS_309: API didática do laboratório, aberta para os testes com curl; a evolução para produção é o autorizador JWT (Cognito), documentada no README.
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "DELETE /tasks/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

# Permite que SOMENTE esta API invoque a Lambda
resource "aws_lambda_permission" "apigateway" {
  statement_id  = "PermitirAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.crud.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}
