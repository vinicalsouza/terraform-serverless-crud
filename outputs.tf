output "api_url" {
  description = "URL base da API HTTP (use /tasks ao final)."
  value       = aws_apigatewayv2_api.http.api_endpoint
}

output "dynamodb_table_name" {
  description = "Nome da tabela DynamoDB das ordens de serviço."
  value       = aws_dynamodb_table.tasks.name
}

output "lambda_function_name" {
  description = "Nome da função Lambda do CRUD."
  value       = aws_lambda_function.crud.function_name
}
