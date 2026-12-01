# COS Platform — architecture (C4 model)

Reverse-engineered from the `cos-platform` Gradle multi-module build: who calls it, what ships inside it, and how the two Spring Boot services work internally.

| File | What it is |
|---|---|
| [`c4-model.html`](c4-model.html) | The illustrated four-tab C4 model. Open it in a browser. |
| [`workspace.dsl`](workspace.dsl) | The same model as Structurizr DSL, the source of truth for diagrams as code. |
| This README | Mermaid versions of each view. These render directly on GitHub, GitLab and in VS Code. |

To render `workspace.dsl` with Structurizr Lite:

```bash
docker run -it --rm -p 8080:8080 -v "$PWD/docs/architecture:/usr/local/structurizr" structurizr/lite
```

---

## C1 — System Context

```mermaid
flowchart TB
    channel["<b>Loan Origination Channel</b><br/><small>broker portal / case system (external)</small>"]
    cos["<b>COS Platform</b><br/><small>credit origination backend — this repository</small>"]
    northgate["<b>Northgate</b><br/><small>identity &amp; business verification (KYC / KYB)</small>"]
    meridian["<b>Meridian</b><br/><small>consumer &amp; commercial credit bureau</small>"]
    sentinel["<b>Sentinel</b><br/><small>compliance / sanctions &amp; PEP screening</small>"]
    clearbank["<b>Clearbank</b><br/><small>bank account verification</small>"]

    channel -- "1 — POST /v1/applications/originate" --> cos
    cos -- "4 — decision (or refer-to-manual-review)" --> channel
    cos -- "2 — verify" --> northgate
    cos -- "2 — fetch" --> meridian
    cos -- "2 — screen" --> sentinel
    cos -- "2 — check" --> clearbank

    classDef ext fill:#e8eae1,stroke:#5c6356,stroke-dasharray:5 4,color:#1c201a
    classDef sys fill:#ffffff,stroke:#0d7a6e,stroke-width:2px,color:#1c201a
    class northgate,meridian,sentinel,clearbank,channel ext
    class cos sys
```

The request and response are synchronous end to end. COS returns a decision, or an `EXTERNAL_DATA_REQUIRED` status, in the same HTTP response. In this repository the four bureaus are never called live. A local WireMock service (`cos-bureau-mocks`) simulates all four.

## C2 — Containers

```mermaid
flowchart TB
    channel["<b>Loan Origination Channel</b><br/><small>external caller</small>"]

    subgraph cos ["COS PLATFORM — cos-platform/ (this repository)"]
        orch["<b>cos-orchestration</b><br/><small>Spring Boot · :8082</small><br/>Entry point. Validates the request, calls DRS,<br/>cycles gathering bureau data (≤ 3×)."]
        drs["<b>cos-decision-service</b><br/><small>Spring Boot + Drools · :8081</small><br/>Decision Rules Service — the 18 party &amp;<br/>application decisions from the Decision Workbook."]
        mocks["<b>cos-bureau-mocks</b><br/><small>WireMock · :9561</small><br/>One instance standing in for all 5 bureau endpoints."]
        domain["<b>cos-domain</b><br/><small>Java library, no port</small><br/>Shared model: Application, Party, Person, Company, Decisions…"]
    end

    bureaus["<b>Northgate · Meridian · Sentinel · Clearbank</b><br/><small>real bureau &amp; verification providers</small>"]

    channel -- "POST /v1/applications/originate" --> orch
    orch -- "POST /v1/applications/evaluate<br/>(up to 3× while EXTERNAL_DATA_REQUIRED)" --> drs
    orch -- "verify / fetch / screen / check" --> mocks
    orch -. "compiles against" .-> domain
    drs -. "compiles against" .-> domain
    mocks -. "simulates (local / dev / test)" .-> bureaus

    classDef ext fill:#e8eae1,stroke:#5c6356,stroke-dasharray:5 4,color:#1c201a
    classDef svc fill:#ffffff,stroke:#0d7a6e,stroke-width:2px,color:#1c201a
    classDef plain fill:#ffffff,stroke:#1c201a,color:#1c201a
    class channel,bureaus,domain ext
    class orch,drs svc
    class mocks plain
```

- **cos-orchestration** is the only module triggered directly by an inbound request. It owns the retry/cycle loop.
- **cos-decision-service** is a stateless rules engine over Drools. It also exposes a test-only chaos-injection header.
- **cos-bureau-mocks** is also a test-only Gradle dependency of cos-orchestration's test sources, not just a runtime HTTP target.
- **cos-domain** holds Jackson-serializable POJOs/enums shared by every module. It is the only compile-time dependency both services share.

## C3 — Components: cos-orchestration

```mermaid
flowchart TB
    ctrl["<b>OrchestrationController</b><br/><small>POST /v1/applications/originate</small>"]
    orch["<b>CreditOriginationOrchestrator</b><br/><small>validate → call DRS → while EXTERNAL_DATA_REQUIRED (≤ 3×): gather → re-call DRS</small><br/><code>maxExternalDataCycles = 3</code>"]
    val["<b>ValidateRequestPayloadService</b><br/><small>rejects malformed applications</small>"]
    drsc["<b>DrsClient</b><br/><small>RetryingCaller + RetryPolicy</small>"]
    drs["cos-decision-service :8081"]
    gather["<b>GatherExternalDataService</b><br/><small>fan-out, concurrency ≤ 5, merges results<br/>back onto Application on the calling thread</small>"]
    kyc["NorthgateKycClient"]
    kyb["NorthgateKybClient"]
    mer["MeridianBureauClient"]
    sen["SentinelComplianceClient"]
    clb["ClearbankVerificationClient"]
    mocks["cos-bureau-mocks :9561"]

    ctrl -- "originate(application)" --> orch
    orch -- "1 · validate payload" --> val
    orch -- "2 · evaluate(application)" --> drsc
    drsc -- "HTTP" --> drs
    orch -- "3 · gather(application)<br/>only while EXTERNAL_DATA_REQUIRED" --> gather
    gather --> kyc & kyb & mer & sen & clb
    kyc & kyb & mer & sen & clb --> mocks
    gather == "re-call DRS — cycle ≤ maxExternalDataCycles" ==> orch

    classDef ext fill:#e8eae1,stroke:#5c6356,stroke-dasharray:5 4,color:#1c201a
    classDef key fill:#ffffff,stroke:#0d7a6e,stroke-width:2px,color:#1c201a
    class drs,mocks ext
    class orch,gather key
    linkStyle 15 stroke:#b5631f,stroke-width:2.5px
```

The orchestrator never sets `Application.status` for a normal decision (approve/decline/refer). It sets it only for `REJECTED` (failed validation), `EXCEPTION` (DRS unreachable) and `EXCEPTION_MANUAL_REVIEW` (cycle limit hit). A normal decision is read from `Application.decisions` / `Party.decisions` instead.

## C3 — Components: cos-decision-service

```mermaid
flowchart TB
    ctrl["<b>DecisionController</b><br/><small>POST /v1/applications/evaluate · X-Chaos-Inject (test-only)</small>"]
    svc["<b>DecisionRulesService</b><br/><small>for each Party, then once for the Application —<br/>all 18 Decision Workbook decisions</small>"]
    pre["<b>PartyRuleEngine</b><br/><small>fresh KieSession per party — 9 table-style<br/>decisions (KYC/KYB, Bureau Score Band…)</small>"]
    pdocs["<b>PartyRequiredDocumentsEvaluator</b><br/><small>runs after PartyRuleEngine, per party</small>"]
    are["<b>ApplicationRuleEngine</b><br/><small>4 ruleset evaluators first, then 1 KieSession<br/>for 3 table-style decisions</small>"]

    subgraph java ["plain Java — no KieSession"]
        e1["ExternalDataRequiredEvaluator"]
        e2["DocumentReviewStatusEvaluator"]
        e3["RequiredDocumentsAppEvaluator"]
        e4["NetIncomeEvaluator"]
    end

    cfg["<b>DroolsConfig</b><br/><small>builds the KieContainer once, at startup</small>"]
    kie["<b>KieContainer</b><br/><small>every .drl / decision table under resources;<br/>a fresh KieSession per evaluation</small>"]

    ctrl -- "evaluate(application)" --> svc
    svc -- "per Party" --> pre
    pre --> pdocs
    svc -- "once" --> are
    are -- "run first, feed the KieSession" --> e1 & e2 & e3 & e4
    pre -- "KieSession per party" --> kie
    are -- "Affordability / Credit Eligibility / Routing" --> kie
    cfg -. "builds (startup)" .-> kie

    classDef key fill:#ffffff,stroke:#0d7a6e,stroke-width:2px,color:#1c201a
    class svc,kie key
```

Each Party is evaluated in its own KieSession, so facts never need a `partyId` correlation key: a session only ever holds one party. Two inputs can't be derived inside that single-party session: cross-party representative authority, and income/repayment arithmetic. Both are precomputed in Java and written onto the fact before the rules run.
