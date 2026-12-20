# Enterprise Incident Response Self-RAG Copilot

A production-style **Self-RAG** demo for cloud operations and incident response. It searches private operational knowledge in Pinecone first, self-grades the retrieved evidence, corrects weak retrieval/generation, and uses **internet search only when the private knowledge base is insufficient**.

The project also demonstrates **LangGraph SQLite persistence memory** so follow-up questions can reuse the same incident context through a stable `thread_id`.

## Architecture

The architecture set lives in [`system_docs/`](system_docs/). The full write-up is in [`system_docs/SystemOverview.md`](system_docs/SystemOverview.md).

| Diagram | File |
| --- | --- |
| System overview | [`system_docs/1-system-overview.png`](system_docs/1-system-overview.png) |
| Self-RAG workflow | [`system_docs/2-self-rag-workflow.png`](system_docs/2-self-rag-workflow.png) |
| Ingestion pipeline | [`system_docs/3-ingestion-pipeline.png`](system_docs/3-ingestion-pipeline.png) |

### System overview

An SRE asks a question in the browser. The request reaches FastAPI, the Self-RAG graph runs in the same service, and the graph calls Pinecone, OpenAI, and Tavily as needed.

![System overview](system_docs/1-system-overview.png)

### Self-RAG workflow

The graph loads conversation memory, contextualizes follow-ups, retrieves private runbooks, grades the evidence, and uses web search only when the knowledge base cannot support the answer.

![Self-RAG workflow](system_docs/2-self-rag-workflow.png)

### Ingestion pipeline

Documents are uploaded or bulk-loaded, then extracted, chunked, embedded, and upserted into Pinecone with stable chunk IDs.

![Ingestion pipeline](system_docs/3-ingestion-pipeline.png)

### Local demo flow

```text
User Incident / Follow-up
        ↓
LangGraph SQLite Memory
        ↓
Contextualize Follow-up
        ↓
Decide Retrieval
        ↓
Private Pinecone Knowledge Base
        ↓
Grade Retrieved Documents
   ┌────┴───────────────┐
Relevant             Weak / Missing
   ↓                      ↓
Generate              Rewrite Query
   ↓                      ↓
IsSUP              Retry Private KB
   ↓                      ↓
Revise if needed   Internet Search Fallback
   ↓                      ↓
IsUSE              Grade Web Evidence
   ↓                      ↓
Final Answer ← Generate → IsSUP → IsUSE
        ↓
SQLite Checkpoint / Memory
```

## Tech stack

- **LangGraph** — Self-RAG workflow, conditional routing, persistent thread state
- **OpenAI** `gpt-5-mini` — routing, query rewriting, generation, relevance grading, IsSUP and IsUSE
- **OpenAI** `text-embedding-3-large` — embeddings for private operational documents
- **Pinecone** — private runbooks/SOPs/postmortems knowledge base
- **Tavily** — controlled internet-search fallback
- **SQLite** — LangGraph persistence memory + simple audit database for the demo
- **FastAPI** — application/API backend
- **HTML/CSS/JavaScript** — incident-command-center UI with document upload
- **Docker** — deployment packaging

## Project structure

```text
CloudOps-Sentinel-Enterprise-Incident-Response-Self-RAG-Copilot/
├── app.py
├── data_ingestion.py          # ONE file to build the Pinecone KB
├── src/
│   ├── config.py
│   ├── db.py
│   ├── ingestion.py
│   ├── models.py
│   ├── self_rag.py
│   └── vectorstore.py
├── documents/                 # initial private knowledge documents
│   ├── checkout-api-runbook.md
│   ├── payments-high-cpu-runbook.md
│   └── deployment-rollback-sop.md
├── system_docs/               # architecture diagrams and overview
│   ├── SystemOverview.md
│   ├── 1-system-overview.png
│   ├── 2-self-rag-workflow.png
│   └── 3-ingestion-pipeline.png
├── templates/index.html
├── static/styles.css
├── static/app.js
├── uploads/                   # documents uploaded through the UI
├── data/                      # SQLite persistence files
├── requirements.txt
├── Dockerfile
├── docker-compose.yml
├── .dockerignore
├── helm/
│   └── incident-response-self-rag/   # Helm chart for Kubernetes
│       └── jobs/
│           └── ingestion-job.yaml    # on-demand data_ingestion.py Job
└── .env.example
```

## 1. Setup

```bash
python -m venv venv
```

Windows:

```bash
venv\Scripts\activate
```

macOS/Linux:

```bash
source venv/bin/activate
```

Install dependencies:

```bash
pip install -r requirements.txt
```

Copy `.env.example` to `.env` and configure:

```env
OPENAI_API_KEY=...
PINECONE_API_KEY=...
TAVILY_API_KEY=...
```

The defaults are:

```env
OPENAI_MODEL=gpt-5-mini
EMBEDDING_MODEL=text-embedding-3-large
EMBEDDING_DIMENSION=3072
PINECONE_INDEX_NAME=cloudops-sentinel-openai-self-rag
PINECONE_NAMESPACE=incident-runbooks
```

> The project intentionally uses a new default Pinecone index name. The earlier local embedding version used a different vector dimension, and Pinecone index dimensions cannot be mixed.

### Run with Docker

Install and start [Docker Desktop](https://www.docker.com/products/docker-desktop/), then configure `.env` as described above. Docker Compose reads that file at runtime.

Build and start the application with Docker Compose:

```bash
docker compose up -d --build
```

Check that the container is running and healthy:

```bash
docker compose ps
```

Open:

```text
http://127.0.0.1:8090
```

The health endpoint is:

```text
http://127.0.0.1:8090/api/health
```

View logs:

```bash
docker compose logs -f app
```

Build the Pinecone knowledge base from the documents in `documents/` inside the container:

```bash
docker compose run --rm app python data_ingestion.py
```

Stop the application:

```bash
docker compose down
```

To run the image with Docker directly, build it and start a container with the same environment file, port mapping, and local directories:

```bash
docker build -t incident-response-self-rag:local .
docker run --rm --name incident-response-self-rag \
  --env-file .env \
  -p 8090:8080 \
  -v "$PWD/data:/app/data" \
  -v "$PWD/uploads:/app/uploads" \
  -v "$PWD/documents:/app/documents:ro" \
  incident-response-self-rag:local
```

The application listens on port 8080 inside the container. Compose publishes it on host port 8090. The mounted `data/` directory keeps the SQLite memory and audit database on the host.

### Deploy the Helm chart on Kubernetes

The Helm chart is in [`helm/incident-response-self-rag`](helm/incident-response-self-rag). It follows the Docker Compose setup: the container listens on port 8080, the service is exposed on port 8090, configuration comes from `.env`, and SQLite data and uploaded files are stored on persistent volumes.

Prerequisites:

- A Kubernetes cluster, such as the Kubernetes cluster included with Docker Desktop
- `kubectl` configured for that cluster
- Helm 3
- A local `.env` file with the application settings
- The application image available to the cluster

Build the image:

```bash
docker build -t incident-response-self-rag:local .
```

When using Docker Desktop Kubernetes, the locally built image is available to the cluster. For another cluster, push the image to a registry and set `image.repository` and `image.tag` in the chart values to that image.

Render and validate the chart before installing it:

```bash
helm lint helm/incident-response-self-rag
helm template incident-response helm/incident-response-self-rag
```

Create a namespace and a Secret from `.env`. The Secret supplies the API keys and other environment variables to the pod:

```bash
kubectl create namespace incident-response
kubectl -n incident-response create secret generic incident-response-self-rag-env \
  --from-env-file=.env
```

Install the chart:

```bash
helm upgrade --install incident-response helm/incident-response-self-rag \
  --namespace incident-response
```

Check the deployment:

```bash
kubectl -n incident-response get pods,svc,pvc
kubectl -n incident-response rollout status deployment/incident-response-self-rag
```

Forward the service to your machine:

```bash
kubectl -n incident-response port-forward svc/incident-response-self-rag 8090:8090
```

Open:

```text
http://127.0.0.1:8090
```

Build the Pinecone knowledge base with the on-demand ingestion Job. The Job runs `python data_ingestion.py` with the same image and Secret as the application. It reads the documents included in the image under `/app/documents`.

```bash
kubectl -n incident-response apply -f helm/incident-response-self-rag/jobs/ingestion-job.yaml
kubectl -n incident-response wait --for=condition=complete job/incident-response-ingestion --timeout=10m
kubectl -n incident-response logs job/incident-response-ingestion
```

The Job is not created by `helm upgrade --install`, so ingestion runs only when you apply the Job manifest.

To run ingestion again, delete the previous Job first. Kubernetes does not rerun a Job that already exists with the same name:

```bash
kubectl -n incident-response delete job incident-response-ingestion
kubectl -n incident-response apply -f helm/incident-response-self-rag/jobs/ingestion-job.yaml
```

Finished Jobs are removed automatically one hour after they finish. If the image uses a different repository or tag, update the `image` field in `helm/incident-response-self-rag/jobs/ingestion-job.yaml` before applying it.

The deployment uses one replica because conversation memory and audit records are stored in SQLite. Persistent volume claims keep `/app/data` and `/app/uploads` across pod restarts. The knowledge documents in `documents/` are included in the container image.

Remove the release:

```bash
helm uninstall incident-response --namespace incident-response
```

Uninstalling the release removes the persistent volume claims created by the chart, along with the SQLite data stored on them.

## 2. Build the entire Pinecone knowledge base with ONE command

Put your initial PDF/TXT/MD/DOCX documents inside `documents/`, then run:

```bash
python data_ingestion.py
```

That one file performs the complete ingestion pipeline. See [`system_docs/3-ingestion-pipeline.png`](system_docs/3-ingestion-pipeline.png) and [`system_docs/SystemOverview.md`](system_docs/SystemOverview.md).

```text
Read .env
  ↓
Create / validate Pinecone index
  ↓
Load ./documents
  ↓
Split documents into chunks
  ↓
OpenAI text-embedding-3-large
  ↓
Upsert to Pinecone
  ↓
Configured namespace is ready
```

The ingestion uses stable chunk IDs, so rerunning the script updates matching vectors rather than blindly generating a new random ID for every chunk.

## 3. Run the application

Either:

```bash
python app.py
```

or:

```bash
uvicorn app:app --reload
```

Open:

```text
http://127.0.0.1:8000
```

## Add new documents from the UI

The left-side **Runbook Vault** accepts:

- PDF
- TXT
- Markdown
- DOCX

When you click **Add to knowledge base**, the backend uses the exact same ingestion layer and OpenAI embedding model as `data_ingestion.py`.

```text
New UI Document
      ↓
FastAPI /api/upload
      ↓
Document Loader + Chunking
      ↓
OpenAI Embeddings
      ↓
EXISTING Pinecone Index
      ↓
EXISTING Namespace
```

So you can prepare the initial knowledge base before recording, then upload another runbook live and immediately ask questions against the expanded knowledge base.

## LangGraph SQLite persistence memory

Every browser incident session has a persistent `thread_id`. The LangGraph workflow is compiled with a SQLite checkpointer and stores checkpoints in:

```text
data/langgraph_memory.sqlite
```

Example video demo:

**Question 1**

> Our checkout API is returning 502 errors after deployment. What should I check first?

**Question 2**

> What should I check next if that doesn't work?

For the second message, the `contextualize` node uses the persisted incident context and converts the follow-up into a standalone operational question before continuing through Self-RAG.

SQLite is intentionally used for the local demonstration. In a production implementation, you can explain that this persistence layer can be replaced with PostgreSQL or another production-grade LangGraph checkpointer/database.

## Important configuration rule

The application and ingestion script both import `src/vectorstore.py`. That means they always use the same:

- OpenAI embedding model
- embedding dimension
- Pinecone index
- Pinecone namespace

This prevents a common RAG mistake where offline ingestion and runtime retrieval use different embeddings or different namespaces.
