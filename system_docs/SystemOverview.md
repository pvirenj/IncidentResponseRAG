CloudOps Sentinel · architecture set

# Self-RAG incident copilot on Google Cloud

The same system you drew for DigitalOcean, re-cut as three diagrams and mapped onto GCP: who talks to what, how the Self-RAG loop decides, and how documents become searchable vectors. Service names and model names are the ones your stack actually uses.

[1 · System overview](#1-system-overview.png) [2 · Self-RAG workflow](#selfrag) [3 · Ingestion pipeline](#ingest) 

## 01System overview

One request, end to end: an SRE asks a question in the browser, the load balancer splits static assets from API calls, Cloud Run runs FastAPI, and the Self-RAG graph runs inside that same container, reaching out to Pinecone, OpenAI and Tavily.

request path browser → API call

One Cloud Run service holds both the API and the Self-RAG graph, so grading loops cost no network hops. The only state outside the container is Cloud SQL; the only traffic leaving Google Cloud is Pinecone, OpenAI and Tavily, all through one NAT address you can allow-list.

### Decisions this diagram commits you to

- **Cloud Run, not GKE.** One container, scale-to-N on requests, no cluster to patch. Keep `min-instances=1` so the first question of the day does not pay a cold start, and set `concurrency=8` because each request holds an LLM call open for seconds, not milliseconds.
- **SQLite becomes Cloud SQL.** Cloud Run's filesystem is ephemeral and multi-instance, so the LangGraph checkpointer moves from `SqliteSaver` to `PostgresSaver` over the Cloud SQL connector. This is the one code change the move actually forces.
- **The UI is not a container.** Static files sit in a bucket behind Cloud CDN, so Nginx disappears entirely. Both origins hang off one load balancer, so the browser sees a single domain and you need no CORS.
- **Pinecone stays.** If you would rather keep everything inside one invoice and VPC, Vertex AI Vector Search is the drop-in; the ingestion job's `upsert` step is the only code that knows the difference.

## 02Self-RAG workflow

The part that makes this more than a RAG chatbot: the graph grades its own evidence before it answers, and when the company knowledge base cannot carry the answer it rewrites the question and goes to the web rather than guessing.

normal path evidence sufficient insufficient — escalate or retry

Steps 1–11 match the numbering in your original drawing. The two diamonds are where Self-RAG differs from plain RAG: the model grades retrieved evidence before generating, and a failed grade escalates to a rewritten query and a web search instead of producing a confident wrong answer.

### What to watch in production

- **The retry budget is a cost ceiling, not a nicety.** Each loop is one rewrite call, one Tavily search and one grading call. With `N = 2` the worst-case question costs roughly five LLM calls; without a cap a bad question can spin.
- **Grading is the cheapest place to save money.** Steps 4 and 8 only need a yes or no with a reason, so they can run on a smaller model than steps 5 and 9, which write the prose.
- **Step 2 is what makes follow-ups work.** "What about staging?" only retrieves anything useful once the previous turns have been folded into a standalone question.
- **Log the grade, not just the answer.** The stored trace of which chunks were rejected is the data that tells you which runbooks are missing from the knowledge base.

## 03Document ingestion pipeline

Your single `data_ingestion.py` script, split into the part that accepts a file and the part that processes it, so an upload returns immediately and a failed PDF does not take the API down with it.

The upload endpoint only validates and stores; everything expensive happens in a Cloud Run job that Pub/Sub can retry. The sha256 registry in Cloud SQL is what keeps a nightly re-index from re-embedding the whole corpus every night.

### Why it is split this way

- **A 90-page PDF outlives an HTTP request.** Extraction plus embedding can run for minutes; doing it inside `/upload` means timeouts, and a retry re-embeds everything already done.
- **Pub/Sub gives you retries for free.** Three attempts, then the message parks in the dead-letter topic with the object name, so a scanned PDF becomes a visible item in `/admin` rather than a silent gap in the knowledge base.
- **Same image, two entrypoints.** The job and the API share one build in Artifact Registry, so chunking logic cannot drift between what was indexed and what is queried.
- **Metadata is what makes filtering possible later.** Carrying service, environment and document version on every chunk is what lets a question about staging avoid retrieving the production runbook.

## 04DigitalOcean → GCP

What each box in your original drawing becomes, and what has to change in code rather than in configuration.

Rows marked “code change” need edits beyond deployment files.

| Original | On Google Cloud | Effort |
| --- | --- | --- |
| Droplet + Docker Compose | Cloud Run service one container per service, no VM to patch | config |
| Nginx reverse proxy | Global external Application Load Balancer + Cloud Armor and managed TLS | config |
| Frontend container (Nginx static) | Cloud Storage + Cloud CDN bucket backend on the same load balancer | config |
| FastAPI + uvicorn | Cloud Run `sentinel-api` min 1 instance, concurrency 8 | config |
| SQLite volume (LangGraph memory) | Cloud SQL for PostgreSQL PostgresSaver checkpointer over the Cloud SQL connector | **code change** |
| SQLite audit log | Cloud SQL tables same instance, separate schema | **code change** |
| Ingestion worker container | Cloud Run job + Pub/Sub Eventarc starts it on object finalize | **code change** |
| `data_ingestion.py` run by hand | Same script as the job entrypoint plus a Cloud Scheduler sweep | small |
| Uploaded files on the droplet disk | Cloud Storage bucket versioned, CMEK, lifecycle rules | **code change** |
| Environment variables in `.env` | Secret Manager mounted at boot through the service account | config |
| Docker images on the droplet | Artifact Registry, built by Cloud Build one image, two entrypoints | config |
| Docker and application logs | Cloud Logging, Monitoring, Trace, Error Reporting structured logs, one trace id per question | small |
| Optional API key auth | Identity-Aware Proxy Google Workspace identity, no passwords in the app | config |
| Pinecone, OpenAI, Tavily | Unchanged egress through Serverless VPC Access and Cloud NAT | none |

### If you want to stay inside one invoice

Two swaps take the external dependencies down to one: Vertex AI Vector Search replaces Pinecone, and Vertex AI (Gemini, or Claude through Model Garden) replaces the OpenAI calls. Both sit behind the same interfaces the graph already uses, so the change lands in the retrieval and generation adapters rather than in the workflow. Tavily has no GCP equivalent, so the web fallback keeps one outbound dependency either way.

Diagrams describe the target deployment, not a deployed system. Figures scale sideways on small screens; each is a single inline SVG, so screenshots into slides come out crisp.