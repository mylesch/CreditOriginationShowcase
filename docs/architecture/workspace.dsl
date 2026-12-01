/*
 * COS Platform — C4 model (Structurizr DSL)
 * Reverse-engineered from the cos-platform Gradle multi-module build.
 * Render with Structurizr Lite:
 *   docker run -it --rm -p 8080:8080 -v "$PWD/docs/architecture:/usr/local/structurizr" structurizr/lite
 */
workspace "COS Platform" "Credit Origination Showcase — architecture" {

    !identifiers hierarchical

    model {
        channel = person "Loan Origination Channel" "Broker portal / case system (external caller)." "External"

        northgate = softwareSystem "Northgate" "Identity & business verification (KYC / KYB)." "External"
        meridian  = softwareSystem "Meridian" "Consumer & commercial credit bureau." "External"
        sentinel  = softwareSystem "Sentinel" "Compliance / sanctions & PEP screening." "External"
        clearbank = softwareSystem "Clearbank" "Bank account verification." "External"

        cos = softwareSystem "COS Platform" "Credit origination backend (this repository)." {

            orchestration = container "cos-orchestration" "Orchestration Service — entry point. Validates the request, calls DRS, and cycles gathering bureau data (max 3 cycles)." "Spring Boot :8082" {
                controller   = component "OrchestrationController" "POST /v1/applications/originate" "Spring MVC controller"
                orchestrator = component "CreditOriginationOrchestrator" "validate -> call DRS -> while routing == EXTERNAL_DATA_REQUIRED (max 3): gather -> re-call DRS. maxExternalDataCycles = 3." "Spring service"
                validator    = component "ValidateRequestPayloadService" "Rejects malformed applications." "Spring service"
                drsClient    = component "DrsClient" "HTTP client to the decision service, using RetryingCaller + RetryPolicy." "HTTP client"
                gather       = component "GatherExternalDataService" "Fan-out with concurrency <= 5; merges results back onto Application on the calling thread." "Spring service"
                kycClient    = component "NorthgateKycClient" "" "HTTP client"
                kybClient    = component "NorthgateKybClient" "" "HTTP client"
                bureauClient = component "MeridianBureauClient" "" "HTTP client"
                sentClient   = component "SentinelComplianceClient" "" "HTTP client"
                cbClient     = component "ClearbankVerificationClient" "" "HTTP client"
            }

            decision = container "cos-decision-service" "Decision Rules Service (DRS): the 18 party & application decisions from the Decision Workbook. Stateless; exposes a test-only chaos-injection header." "Spring Boot + Drools :8081" {
                controller      = component "DecisionController" "POST /v1/applications/evaluate; X-Chaos-Inject header (test-only)." "Spring MVC controller"
                service         = component "DecisionRulesService" "For each Party, then once for the Application: all 18 Decision Workbook decisions." "Spring service"
                partyEngine     = component "PartyRuleEngine" "Fresh KieSession per party: 9 table-style decisions (KYC/KYB, Bureau Score Band...)." "Drools"
                partyDocs       = component "PartyRequiredDocumentsEvaluator" "Runs after PartyRuleEngine, per party." "Java"
                appEngine       = component "ApplicationRuleEngine" "4 ruleset evaluators first, then 1 KieSession for 3 table-style decisions (Affordability / Credit Eligibility / Routing). Runs once, after every party." "Drools"
                extDataEval     = component "ExternalDataRequiredEvaluator" "" "Plain Java"
                docReviewEval   = component "DocumentReviewStatusEvaluator" "" "Plain Java"
                reqDocsAppEval  = component "RequiredDocumentsAppEvaluator" "" "Plain Java"
                netIncomeEval   = component "NetIncomeEvaluator" "" "Plain Java"
                droolsConfig    = component "DroolsConfig" "Builds the KieContainer once, at startup." "Spring config"
                kieContainer    = component "KieContainer" "Every .drl / decision table under resources; a fresh KieSession is created per evaluation." "Drools"
            }

            mocks = container "cos-bureau-mocks" "One WireMock instance standing in for all 5 bureau endpoints. Also a test-only Gradle dependency of cos-orchestration's test sources." "WireMock :9561" "Mock"

            domain = container "cos-domain" "Shared model (Application, Party, Person, Company, Decisions...). Jackson-serializable POJOs/enums; no port." "Java library" "Library"
        }

        # --- Context relationships ---
        channel -> cos "1 — POST /v1/applications/originate; receives decision (or refer-to-manual-review)" "HTTPS/JSON, synchronous"
        cos -> northgate "Verifies identity / business"
        cos -> meridian  "Fetches credit reports"
        cos -> sentinel  "Screens sanctions / PEP"
        cos -> clearbank "Checks bank accounts"

        # --- Container relationships ---
        channel -> cos.orchestration "POST /v1/applications/originate" "HTTPS/JSON"
        cos.orchestration -> cos.decision "POST /v1/applications/evaluate (up to 3x while EXTERNAL_DATA_REQUIRED)" "HTTP/JSON"
        cos.orchestration -> cos.mocks "verify / fetch / screen / check" "HTTP/JSON"
        cos.orchestration -> cos.domain "Compiles against" "Gradle"
        cos.decision -> cos.domain "Compiles against" "Gradle"
        cos.mocks -> northgate "Simulates (local / dev / test)"
        cos.mocks -> meridian  "Simulates (local / dev / test)"
        cos.mocks -> sentinel  "Simulates (local / dev / test)"
        cos.mocks -> clearbank "Simulates (local / dev / test)"

        # --- Component relationships: cos-orchestration ---
        channel -> cos.orchestration.controller "POST /v1/applications/originate"
        cos.orchestration.controller -> cos.orchestration.orchestrator "originate(application)"
        cos.orchestration.orchestrator -> cos.orchestration.validator "1 · validate payload"
        cos.orchestration.orchestrator -> cos.orchestration.drsClient "2 · evaluate(application); re-called each cycle (<= maxExternalDataCycles)"
        cos.orchestration.orchestrator -> cos.orchestration.gather "3 · gather(application) — only while EXTERNAL_DATA_REQUIRED"
        cos.orchestration.drsClient -> cos.decision "HTTP"
        cos.orchestration.gather -> cos.orchestration.kycClient "fan-out"
        cos.orchestration.gather -> cos.orchestration.kybClient "fan-out"
        cos.orchestration.gather -> cos.orchestration.bureauClient "fan-out"
        cos.orchestration.gather -> cos.orchestration.sentClient "fan-out"
        cos.orchestration.gather -> cos.orchestration.cbClient "fan-out"
        cos.orchestration.kycClient -> cos.mocks "HTTP"
        cos.orchestration.kybClient -> cos.mocks "HTTP"
        cos.orchestration.bureauClient -> cos.mocks "HTTP"
        cos.orchestration.sentClient -> cos.mocks "HTTP"
        cos.orchestration.cbClient -> cos.mocks "HTTP"

        # --- Component relationships: cos-decision-service ---
        cos.orchestration -> cos.decision.controller "POST /v1/applications/evaluate"
        cos.decision.controller -> cos.decision.service "evaluate(application)"
        cos.decision.service -> cos.decision.partyEngine "per Party"
        cos.decision.partyEngine -> cos.decision.partyDocs "then, per party"
        cos.decision.service -> cos.decision.appEngine "once, after every party"
        cos.decision.appEngine -> cos.decision.extDataEval "runs first (plain Java)"
        cos.decision.appEngine -> cos.decision.docReviewEval "runs first (plain Java)"
        cos.decision.appEngine -> cos.decision.reqDocsAppEval "runs first (plain Java)"
        cos.decision.appEngine -> cos.decision.netIncomeEval "runs first (plain Java)"
        cos.decision.partyEngine -> cos.decision.kieContainer "KieSession per party"
        cos.decision.appEngine -> cos.decision.kieContainer "Affordability / Credit Eligibility / Routing"
        cos.decision.droolsConfig -> cos.decision.kieContainer "builds (startup)"
    }

    views {
        systemContext cos "C1-Context" {
            include *
            autoLayout tb
            description "Who sends applications into COS, and which outside parties it clears an application against."
        }

        container cos "C2-Container" {
            include *
            autoLayout tb
            description "Four Gradle modules, three of them running services. cos-domain ships inside the other two."
        }

        component cos.orchestration "C3-Orchestration" {
            include *
            autoLayout tb
            description "The retry/cycle loop: while DRS asks for more data, orchestration fetches it and re-calls DRS (max 3 cycles)."
        }

        component cos.decision "C3-DecisionService" {
            include *
            autoLayout tb
            description "Plain-Java ruleset evaluators run first; Drools table decisions run in a KieSession."
        }

        styles {
            element "Person" {
                shape Person
            }
            element "Software System" {
                background #0d7a6e
                color #ffffff
            }
            element "Container" {
                background #ffffff
                color #1c201a
                stroke #0d7a6e
            }
            element "Component" {
                background #ffffff
                color #1c201a
                stroke #1c201a
            }
            element "External" {
                background #e8eae1
                color #1c201a
                stroke #5c6356
                border dashed
            }
            element "Mock" {
                border dashed
            }
            element "Library" {
                shape Component
                background #e8eae1
                border dashed
            }
        }
    }
}
