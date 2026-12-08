// API de ordens de serviço ("tasks") — CRUD serverless
//
// Boas práticas aplicadas (workshop serverless AWS User Groups):
//   - O cliente do DynamoDB é criado FORA do handler: o ambiente de execução
//     da Lambda é reutilizado entre invocações, então o SDK e a conexão não
//     são recriados a cada requisição (menos latência e custo).
//   - Nada de estado da requisição em variável global: tudo que muda por
//     requisição vive dentro do handler.
//   - Nenhuma credencial no código: a Lambda usa a IAM Role anexada.
//   - Respostas sempre em JSON, com statusCode explícito.

const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const {
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
  GetCommand,
  UpdateCommand,
  DeleteCommand,
} = require("@aws-sdk/lib-dynamodb");
const { randomUUID } = require("node:crypto");

// Fora do handler: executado uma única vez por ambiente de execução.
const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.TABLE_NAME;

const HEADERS = { "Content-Type": "application/json" };

function resposta(statusCode, corpo) {
  return {
    statusCode,
    headers: HEADERS,
    body: JSON.stringify(corpo),
  };
}

function erro(statusCode, mensagem) {
  return resposta(statusCode, { mensagem });
}

function corpoJson(event) {
  if (!event.body) return {};
  try {
    return JSON.parse(event.body);
  } catch {
    return null; // JSON inválido
  }
}

// POST /tasks — cria uma ordem de serviço
async function criarTask(event) {
  const dados = corpoJson(event);
  if (dados === null) return erro(400, "Corpo da requisição não é um JSON válido.");
  if (!dados.title) return erro(400, "O campo 'title' é obrigatório.");

  const task = {
    id: randomUUID(),
    title: dados.title,
    assignedTo: dados.assignedTo ?? null,
    done: false,
    createdAt: new Date().toISOString(),
  };

  await docClient.send(new PutCommand({ TableName: TABLE_NAME, Item: task }));
  return resposta(201, task);
}

// GET /tasks — lista todas as ordens de serviço
async function listarTasks() {
  const resultado = await docClient.send(new ScanCommand({ TableName: TABLE_NAME }));
  return resposta(200, { tasks: resultado.Items ?? [] });
}

// GET /tasks/{id} — busca uma ordem de serviço
async function buscarTask(id) {
  const resultado = await docClient.send(
    new GetCommand({ TableName: TABLE_NAME, Key: { id } })
  );
  if (!resultado.Item) return erro(404, "Task não encontrada.");
  return resposta(200, resultado.Item);
}

// PUT /tasks/{id} — atualiza título, responsável e/ou conclusão
async function atualizarTask(id, event) {
  const dados = corpoJson(event);
  if (dados === null) return erro(400, "Corpo da requisição não é um JSON válido.");

  const nomes = {};
  const valores = {};
  const conjuntos = [];

  if (dados.title !== undefined) {
    nomes["#title"] = "title";
    valores[":title"] = dados.title;
    conjuntos.push("#title = :title");
  }
  if (dados.assignedTo !== undefined) {
    valores[":assignedTo"] = dados.assignedTo;
    conjuntos.push("assignedTo = :assignedTo");
  }
  if (dados.done !== undefined) {
    valores[":done"] = Boolean(dados.done);
    conjuntos.push("done = :done");
  }
  if (conjuntos.length === 0) {
    return erro(400, "Nada para atualizar: envie title, assignedTo ou done.");
  }

  try {
    const resultado = await docClient.send(
      new UpdateCommand({
        TableName: TABLE_NAME,
        Key: { id },
        UpdateExpression: `SET ${conjuntos.join(", ")}`,
        ExpressionAttributeNames: Object.keys(nomes).length ? nomes : undefined,
        ExpressionAttributeValues: valores,
        ConditionExpression: "attribute_exists(id)",
        ReturnValues: "ALL_NEW",
      })
    );
    return resposta(200, resultado.Attributes);
  } catch (e) {
    if (e.name === "ConditionalCheckFailedException") {
      return erro(404, "Task não encontrada.");
    }
    throw e;
  }
}

// DELETE /tasks/{id} — remove uma ordem de serviço
async function removerTask(id) {
  try {
    await docClient.send(
      new DeleteCommand({
        TableName: TABLE_NAME,
        Key: { id },
        ConditionExpression: "attribute_exists(id)",
      })
    );
    return resposta(204, {});
  } catch (e) {
    if (e.name === "ConditionalCheckFailedException") {
      return erro(404, "Task não encontrada.");
    }
    throw e;
  }
}

exports.handler = async (event) => {
  const rota = event.routeKey ?? "";
  const id = event.pathParameters?.id;

  try {
    switch (rota) {
      case "POST /tasks":
        return await criarTask(event);
      case "GET /tasks":
        return await listarTasks();
      case "GET /tasks/{id}":
        return await buscarTask(id);
      case "PUT /tasks/{id}":
        return await atualizarTask(id, event);
      case "DELETE /tasks/{id}":
        return await removerTask(id);
      default:
        return erro(404, "Rota não encontrada.");
    }
  } catch (e) {
    console.error("Erro ao processar a requisição:", e);
    return erro(500, "Erro interno ao processar a requisição.");
  }
};
