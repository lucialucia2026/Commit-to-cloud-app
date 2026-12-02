output "website_url" {
  value = local.website_origin
}

output "api_url" {
  value = aws_apigatewayv2_api.http.api_endpoint
}

output "smoke_token_secret_name" {
  value = aws_secretsmanager_secret.smoke_token.name
}
