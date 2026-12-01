```mermaid
C4Container
  title Container Container Diagram for COS
  System(los, "Loan Origination System", "A system for receiving loans on behalf of an applicant and processing them through COS")
  System(meridian, "Meridian Bureau", "Credit Bureau")
  System(northgate, "Northgate Identity Services", "Identity Verification")
  System(sentinel, "Sentinel Compliance Screening", "Compliance/AML screening")
  System(clearbank, "Clearbank Verification Service", "Bank account verification")
  System_Boundary(cos, "COS", "boundary") {
    Container(ds, "Decision Service", "Java, Drools")
    Container(orch, "Orchestration Service", "Java, Spring Boot")
    Container(domain, "Domain Model", "Java")
    Rel(orch, domain, "Uses")
    Rel(ds, domain, "Uses")
    Rel(orch, ds, "Calls", "HTTP")
    Rel(orch, meridian, "Calls", "HTTP")
    Rel(orch, northgate, "Calls", "HTTP")
    Rel(orch, sentinel, "Calls", "HTTP")
    Rel(orch, clearbank, "Calls", "HTTP")
  }
  Rel(los, orch, "Submits application for processing", "HTTP")
  
