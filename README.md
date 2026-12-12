# Projeto 5 — CRUD serverless com Lambda (Node.js 20) e DynamoDB

Uma API de **ordens de serviço** ("tasks") 100% serverless — o caso real
estudado no workshop serverless dos AWS User Groups (uma empresa com
técnicos em campo controlando ordens de serviço): uso intermitente, equipe
pequena e escala automática pedem Lambda + DynamoDB, não servidor ligado.

- **DynamoDB** em modo `PAY_PER_REQUEST` (paga por requisição, escala a
  zero) com point-in-time recovery ligado
- **Lambda em Node.js 20** com o CRUD completo, seguindo as boas práticas
  do workshop: cliente do DynamoDB criado **fora do handler** (reaproveita
  o ambiente de execução), nada de credencial no código, timeout e memória
  definidos
- **API Gateway (HTTP API)** — mais simples e ~70% mais barata que a REST
  API, com as rotas do CRUD
- **IAM Role de menor privilégio**: só logs no CloudWatch e as ações do
  CRUD **somente** na tabela deste projeto

## Rotas da API

| Método   | Rota           | O que faz                                  |
| -------- | -------------- | ------------------------------------------ |
| `POST`   | `/tasks`       | Cria uma ordem de serviço                  |
| `GET`    | `/tasks`       | Lista todas as ordens de serviço           |
| `GET`    | `/tasks/{id}`  | Busca uma ordem de serviço                 |
| `PUT`    | `/tasks/{id}`  | Atualiza título, responsável ou conclusão  |
| `DELETE` | `/tasks/{id}`  | Remove uma ordem de serviço                |

## Pré-requisitos

- AWS CLI configurado com uma conta (`aws configure`)
- Terraform >= 1.2.0 instalado

## Como usar

```bash
terraform init
terraform plan
terraform apply
```

Testando a API (troque `<url>` pela saída `api_url`):

```bash
# Criar uma ordem de serviço
curl -X POST "<url>/tasks" \
  -H "Content-Type: application/json" \
  -d '{ "title": "Manutenção split 12000 BTU", "assignedTo": "carlos" }'

# Listar
curl "<url>/tasks"

# Concluir (use o id retornado na criação)
curl -X PUT "<url>/tasks/<id>" \
  -H "Content-Type: application/json" \
  -d '{ "done": true }'

# Remover
curl -X DELETE "<url>/tasks/<id>"
```

## Estrutura

```
serverless-crud-dynamodb/
├── main.tf        # DynamoDB, IAM, Lambda e API Gateway
├── variables.tf
├── outputs.tf
└── src/
    ├── index.js   # o handler do CRUD (cliente DynamoDB fora do handler)
    └── package.json
```

## Personalizar

| Variável       | Padrão               | Descrição                    |
| -------------- | -------------------- | ---------------------------- |
| `aws_region`   | `us-east-1`          | Região da AWS                |
| `project_name` | `workshop-mauro-crud`| Prefixo dos nomes e das tags |

## Custos estimados

Tudo aqui entra no **Free Tier** permanente da AWS em volume de laboratório:

- **Lambda**: 1 milhão de requisições grátis/mês + 400 mil GB-segundos.
- **DynamoDB PAY_PER_REQUEST**: 25 GB de armazenamento grátis; leituras e
  escritas de laboratório custam centavos.
- **API Gateway (HTTP API)**: ~US$ 1,00 por milhão de requisições (o 1º ano
  tem 1 milhão grátis/mês na conta nova).
- Mesmo fora do Free Tier, um laboratório como este custa **centavos**.
  Ainda assim, rode `terraform destroy` ao terminar.

## O que este projeto demonstra

Arquitetura serverless de verdade (sem servidor para gerenciar), CRUD
completo com persistência, IAM de menor privilégio com recurso específico,
boas práticas de handler Lambda e escolha consciente entre HTTP API e
REST API.

## Evolução para produção

A API do laboratório é aberta para facilitar os testes com `curl`. Num
sistema real, os próximos passos (estudados no workshop) seriam:

- **Autorizador JWT com Amazon Cognito** nas rotas (`authorization_type = "JWT"`),
  para cada técnico só mexer nas próprias ordens de serviço;
- **Throttling** no stage, para proteger a API de picos e abuso;
- Rota `GET /tasks/{id}` com índice por responsável, em vez de `Scan`.

## Remover tudo

```bash
terraform destroy
```


---

© 2026 Vinícius Almendanha de Souza / Forja Tech — Todos os Direitos Reservados. Este repositório é uma demonstração de portfólio. O produto completo — pacote organizado com os projetos, guia prático e licença de uso para projetos próprios e de clientes — é o kit "Terraform AWS na Prática", disponível nas lojas oficiais. É proibida a revenda ou redistribuição do kit.
