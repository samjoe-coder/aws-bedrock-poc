param(
    [string]$RootPath = (Join-Path $PSScriptRoot "..\seed-data"),
    [string]$Variant = "default"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$script:Variant = $Variant
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

$firstNames = @(
    "Avery", "Jordan", "Taylor", "Casey", "Morgan", "Riley", "Quinn", "Cameron", "Hayden", "Logan",
    "Parker", "Skyler", "Elliot", "Reese", "Drew", "Rowan", "Sam", "Blake", "Jamie", "Alex"
)

$lastNames = @(
    "Patel", "Nguyen", "Chen", "Rivera", "Murphy", "Turner", "Campbell", "Brooks", "Reed", "Watson",
    "Gomez", "Foster", "Diaz", "Price", "Bennett", "Ward", "Kelly", "Hayes", "Coleman", "Perry"
)

$departmentProfiles = @{
    engineering = @{
        Label        = "Engineering"
        Prefix       = "ENG"
        Teams        = @("Platform Reliability", "Developer Experience", "Observability", "Edge Services", "Architecture Council")
        PartnerTeams = @("Security Engineering", "Data Platform", "Release Management", "Customer Success Engineering")
        Systems      = @("customer-api", "billing-worker", "artifact-registry", "edge-gateway", "deploy-orchestrator", "service-catalog")
        Workstreams  = @("Q2 hardening", "summer release train", "rollback readiness review", "service ownership refresh", "staging sanitization")
        Locations    = @("Ashburn", "Dublin", "Portland", "Frankfurt")
        Artifacts    = @("checkout-service repo", "identity SDK", "release dashboard", "service ownership matrix", "deployment template")
        Metrics      = @(
            @{ Name = "Median deployment prep"; Min = 6; Max = 22; Unit = "hours" },
            @{ Name = "Rollback drill coverage"; Min = 84; Max = 99; Unit = "percent" },
            @{ Name = "Release verification completion"; Min = 88; Max = 100; Unit = "percent" },
            @{ Name = "Escalations per month"; Min = 1; Max = 7; Unit = "count" }
        )
    }
    hr = @{
        Label        = "HR"
        Prefix       = "HR"
        Teams        = @("People Operations", "Talent Operations", "Employee Relations", "Compensation", "Benefits Team")
        PartnerTeams = @("Legal Operations", "Payroll Support", "Learning Programs", "Manager Enablement")
        Systems      = @("Workday", "Greenhouse", "Learning Hub", "People Insights", "Benefits Portal")
        Workstreams  = @("manager enablement", "mid-year calibration", "open enrollment 2026", "new hire readiness", "offboarding coordination")
        Locations    = @("Austin", "Chicago", "Seattle", "Toronto")
        Artifacts    = @("manager toolkit", "benefits enrollment packet", "performance memo", "learning reimbursement form", "offboarding checklist")
        Metrics      = @(
            @{ Name = "Median case review time"; Min = 8; Max = 36; Unit = "hours" },
            @{ Name = "Manager acknowledgement rate"; Min = 78; Max = 98; Unit = "percent" },
            @{ Name = "Escalated employee cases"; Min = 2; Max = 14; Unit = "count" },
            @{ Name = "Completion of required documentation"; Min = 86; Max = 100; Unit = "percent" }
        )
    }
    it = @{
        Label        = "IT"
        Prefix       = "IT"
        Teams        = @("Service Desk", "Endpoint Services", "Enterprise Access", "Desktop Engineering", "Security Operations")
        PartnerTeams = @("Identity Governance", "Network Engineering", "Field Support", "Infrastructure Operations")
        Systems      = @("Okta", "GlobalProtect", "Jamf", "Intune", "ServiceNow", "Wireless Controller")
        Workstreams  = @("device lifecycle refresh", "wireless onboarding", "identity cleanup", "service desk backlog reduction", "vpn reliability tuning")
        Locations    = @("New York", "Atlanta", "London", "Phoenix")
        Artifacts    = @("laptop baseline", "vpn profile", "wireless certificate pack", "software approval list", "access review workbook")
        Metrics      = @(
            @{ Name = "Median ticket resolution"; Min = 4; Max = 30; Unit = "hours" },
            @{ Name = "First-contact resolution"; Min = 62; Max = 91; Unit = "percent" },
            @{ Name = "Privileged access exceptions"; Min = 1; Max = 9; Unit = "count" },
            @{ Name = "Endpoint compliance coverage"; Min = 83; Max = 99; Unit = "percent" }
        )
    }
    finance = @{
        Label        = "Finance"
        Prefix       = "FIN"
        Teams        = @("Finance Operations", "Accounts Payable", "FP&A", "Controller", "Procurement Operations")
        PartnerTeams = @("Treasury", "Legal Operations", "Vendor Management", "Business Operations")
        Systems      = @("NetSuite", "Coupa", "Expense Hub", "Close Calendar", "Vendor Portal", "Forecast Console")
        Workstreams  = @("month-end close", "Q3 forecast refresh", "vendor onboarding", "expense audit", "capital review")
        Locations    = @("Boston", "Denver", "San Jose", "Amsterdam")
        Artifacts    = @("vendor packet", "expense batch", "close calendar", "capital request form", "budget workbook")
        Metrics      = @(
            @{ Name = "Median approval turnaround"; Min = 10; Max = 48; Unit = "hours" },
            @{ Name = "Invoices cleared on schedule"; Min = 82; Max = 99; Unit = "percent" },
            @{ Name = "Open approval exceptions"; Min = 1; Max = 12; Unit = "count" },
            @{ Name = "Forecast variance review completion"; Min = 80; Max = 98; Unit = "percent" }
        )
    }
}

function Ensure-Directory {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path | Out-Null
    }
}

function ConvertTo-Slug {
    param([string]$Value)

    return (($Value.ToLower() -replace "[^a-z0-9]+", "-").Trim("-"))
}

function Write-MetadataSidecar {
    param(
        [string]$FilePath,
        [hashtable]$Metadata
    )

    $sidecarPath = "$FilePath.metadata.json"
    $payload = @{
        metadataAttributes = $Metadata
    }
    $json = $payload | ConvertTo-Json -Depth 4 -Compress
    [System.IO.File]::WriteAllText($sidecarPath, $json, $utf8NoBom)
}

function Get-StableSeed {
    param([string[]]$Parts)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $joined = (@($script:Variant) + $Parts) -join "|"
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($joined)
        $hash = $sha.ComputeHash($bytes)
        return [int]([BitConverter]::ToUInt32($hash, 0) % [int]::MaxValue)
    }
    finally {
        $sha.Dispose()
    }
}

function New-SeededRandom {
    param([string[]]$Parts)

    return [System.Random]::new((Get-StableSeed -Parts $Parts))
}

function Get-RandomItem {
    param(
        [System.Random]$Random,
        [object[]]$Items
    )

    return $Items[$Random.Next(0, $Items.Count)]
}

function Get-RandomItems {
    param(
        [System.Random]$Random,
        [object[]]$Items,
        [int]$Count
    )

    return @($Items | Sort-Object { $Random.Next() } | Select-Object -First ([Math]::Min($Count, $Items.Count)))
}

function New-PersonName {
    param([System.Random]$Random)

    return "{0} {1}" -f (Get-RandomItem -Random $Random -Items $firstNames), (Get-RandomItem -Random $Random -Items $lastNames)
}

function Format-MetricValue {
    param(
        [hashtable]$Metric,
        [int]$Value
    )

    switch ($Metric.Unit) {
        "percent" { return "{0}%" -f $Value }
        "hours" { return "{0} hours" -f $Value }
        default { return [string]$Value }
    }
}

function ConvertTo-MarkdownTable {
    param(
        [array]$Rows,
        [array]$Columns
    )

    $header = "| " + (($Columns | ForEach-Object { $_.Header }) -join " | ") + " |"
    $divider = "| " + (($Columns | ForEach-Object { "---" }) -join " | ") + " |"
    $lines = @($header, $divider)

    foreach ($row in $Rows) {
        $cells = foreach ($column in $Columns) {
            [string]$row[$column.Key]
        }
        $lines += "| " + ($cells -join " | ") + " |"
    }

    return $lines -join [Environment]::NewLine
}

function ConvertTo-HtmlTable {
    param(
        [array]$Rows,
        [array]$Columns
    )

    $headerCells = ($Columns | ForEach-Object {
        "<th>{0}</th>" -f [System.Net.WebUtility]::HtmlEncode($_.Header)
    }) -join ""

    $bodyRows = foreach ($row in $Rows) {
        $cells = ($Columns | ForEach-Object {
            $value = [string]$row[$_.Key]
            "<td>{0}</td>" -f [System.Net.WebUtility]::HtmlEncode($value)
        }) -join ""
        "<tr>{0}</tr>" -f $cells
    }

    return "<table><thead><tr>{0}</tr></thead><tbody>{1}</tbody></table>" -f $headerCells, ($bodyRows -join "")
}

function Get-WorkflowStages {
    param([string]$DocType)

    switch ($DocType) {
        "runbook" { return @("request intake", "pre-check", "approval", "execution", "verification") }
        "policy" { return @("draft review", "control validation", "owner signoff", "communication", "audit sample") }
        "workflow" { return @("request", "triage", "validation", "approval", "handoff") }
        "faq" { return @("question intake", "knowledge lookup", "owner response", "publish", "review") }
        "report" { return @("source pull", "variance review", "owner signoff", "distribution", "follow-up") }
        "catalog" { return @("entry review", "dependency check", "owner verify", "publish", "refresh cycle") }
        "template" { return @("request draft", "manager comments", "approver signoff", "record finalization", "archive") }
        default { return @("request", "review", "approval", "publish", "follow-up") }
    }
}

function New-StageNote {
    param(
        [string]$Stage,
        [hashtable]$Context,
        [System.Random]$Random
    )

    switch -Regex ($Stage) {
        "request|intake|draft|source" {
            return "Logged the {0} item in {1} and tagged it with {2} and {3}." -f $Context.Artifact, $Context.System, $Context.Keyword1, $Context.Keyword2
        }
        "triage|review|validation|check|lookup" {
            return "Reviewed evidence in queue {0} and compared the request against the {1} control set." -f $Context.Queue, $Context.Keyword1
        }
        "approval|signoff|execution|communication" {
            return "Prepared the handoff for {0} after coordination with {1}." -f $Context.Channel, $Context.PartnerTeam
        }
        default {
            return "Closed the stage after reconciling {0} with {1} and recording the outcome." -f $Context.System, $Context.SecondarySystem
        }
    }
}

function New-CaseSummary {
    param(
        [string]$Department,
        [hashtable]$Context,
        [System.Random]$Random
    )

    $verb = Get-RandomItem -Random $Random -Items @("reviewed", "triaged", "reconciled", "re-routed", "approved", "escalated")

    switch ($Department) {
        "engineering" {
            return "The {0} team {1} a {2} item for {3} after {4} exposed a dependency check." -f $Context.Team, $verb, $Context.Workstream, $Context.Artifact, $Context.SecondarySystem
        }
        "hr" {
            return "A manager-facing request tied to {0} was {1} by {2} before an employee response was drafted." -f $Context.Artifact, $verb, $Context.Team
        }
        "it" {
            return "A support request touching {0} and {1} was {2} for a user based in {3}." -f $Context.System, $Context.Artifact, $verb, $Context.Location
        }
        default {
            return "A finance control item for {0} was {1} after {2} surfaced a matching approval dependency." -f $Context.Artifact, $verb, $Context.SecondarySystem
        }
    }
}

function New-ScenarioDescription {
    param([string]$Department, [hashtable]$Context)

    switch ($Department) {
        "engineering" {
            return "This synthetic scenario models the {0} team preparing a change for {1} during the {2} workstream. The example assumes a release window coordinated from {3} and a secondary dependency on {4}." -f $Context.Team, $Context.System, $Context.Workstream, $Context.Location, $Context.SecondarySystem
        }
        "hr" {
            return "This synthetic scenario models a people-process request routed through {0} using {1}. The case starts with a manager submission, passes through {2}, and records only the minimum details needed for a controlled response." -f $Context.Team, $Context.System, $Context.PartnerTeam
        }
        "it" {
            return "This synthetic scenario models a support workflow owned by {0}. It traces a request that touches {1}, uses {2} as a secondary system, and remains bound to the stated SLA unless an exception flag is raised." -f $Context.Team, $Context.System, $Context.SecondarySystem
        }
        default {
            return "This synthetic scenario models a controlled finance workflow in {0}, recorded in {1}, with downstream review by {2} before any approval or payment is finalized." -f $Context.Team, $Context.System, $Context.PartnerTeam
        }
    }
}

function New-SyntheticContext {
    param(
        [string]$Department,
        [hashtable]$Topic,
        [string]$Format
    )

    $profile = $departmentProfiles[$Department]
    $random = New-SeededRandom -Parts @($Department, $Topic.Title, $Topic.DocType, $Format)

    $team = Get-RandomItem -Random $random -Items $profile.Teams
    $partnerTeam = Get-RandomItem -Random $random -Items $profile.PartnerTeams
    $system = Get-RandomItem -Random $random -Items $profile.Systems
    $alternateSystems = @($profile.Systems | Where-Object { $_ -ne $system })
    $secondarySystem = if ($alternateSystems.Count -gt 0) { Get-RandomItem -Random $random -Items $alternateSystems } else { $system }
    $workstream = Get-RandomItem -Random $random -Items $profile.Workstreams
    $artifact = Get-RandomItem -Random $random -Items $profile.Artifacts
    $location = Get-RandomItem -Random $random -Items $profile.Locations

    $leadName = New-PersonName -Random $random
    $reviewerName = New-PersonName -Random $random
    $requestorName = New-PersonName -Random $random
    $effectiveDate = (Get-Date "2026-01-08").AddDays($random.Next(0, 220))
    $reviewDate = $effectiveDate.AddDays($random.Next(60, 180))
    $workflowId = "{0}-{1:D4}" -f $profile.Prefix, $random.Next(1000, 9999)
    $documentId = "{0}-{1}-{2}" -f $profile.Prefix, $Topic.DocType.ToUpper(), $random.Next(100, 999)
    $queue = "{0}-Q{1:D2}" -f $profile.Prefix, $random.Next(1, 20)
    $slaHours = $random.Next(8, 49)
    $riskRating = Get-RandomItem -Random $random -Items @("low", "medium", "high")
    $trendOptions = @("up slightly", "flat", "down slightly")

    $controlPoints = @(
        [ordered]@{ checkpoint = "Primary owner"; value = $Topic.Owner; rationale = "Keeps approval authority tied to a named function." },
        [ordered]@{ checkpoint = "Operating team"; value = $team; rationale = "Anchors daily execution with the team that maintains the workflow." },
        [ordered]@{ checkpoint = "System of record"; value = $system; rationale = "Provides the audit trail and final status for the synthetic case." },
        [ordered]@{ checkpoint = "Escalation channel"; value = $Topic.Channel; rationale = "Centralizes time-sensitive questions and exception handoffs." },
        [ordered]@{ checkpoint = "Review cadence"; value = $Topic.ReviewCadence; rationale = "Reduces the risk of stale operational guidance." }
    )

    $metricSnapshots = @()
    foreach ($metric in (Get-RandomItems -Random $random -Items $profile.Metrics -Count 3)) {
        $value = $random.Next($metric.Min, $metric.Max + 1)
        $metricSnapshots += [ordered]@{
            name  = $metric.Name
            value = Format-MetricValue -Metric $metric -Value $value
            trend = Get-RandomItem -Random $random -Items $trendOptions
        }
    }

    $context = [ordered]@{
        Title          = $Topic.Title
        Department     = $Department
        DepartmentLabel = $profile.Label
        DocType        = $Topic.DocType
        Audience       = $Topic.Audience
        Sensitivity    = $Topic.Sensitivity
        Owner          = $Topic.Owner
        ReviewCadence  = $Topic.ReviewCadence
        Channel        = $Topic.Channel
        Keywords       = $Topic.Keywords
        Body           = $Topic.Body
        DocumentId     = $documentId
        WorkflowId     = $workflowId
        LeadName       = $leadName
        ReviewerName   = $reviewerName
        RequestorName  = $requestorName
        Team           = $team
        PartnerTeam    = $partnerTeam
        System         = $system
        SecondarySystem = $secondarySystem
        Workstream     = $workstream
        Artifact       = $artifact
        Location       = $location
        EffectiveDate  = $effectiveDate.ToString("yyyy-MM-dd")
        ReviewDate     = $reviewDate.ToString("yyyy-MM-dd")
        Queue          = $queue
        SlaHours       = $slaHours
        RiskRating     = $riskRating
        ControlPoints  = $controlPoints
        MetricSnapshots = $metricSnapshots
        Format         = $Format
    }

    $context.Scenario = New-ScenarioDescription -Department $Department -Context $context

    $workflowRows = @()
    $baseDate = $effectiveDate.AddDays(-$random.Next(10, 35))
    $workflowContext = @{
        Artifact        = $artifact
        System          = $system
        SecondarySystem = $secondarySystem
        Keyword1        = $Topic.Keywords[0]
        Keyword2        = $Topic.Keywords[1]
        Queue           = $queue
        PartnerTeam     = $partnerTeam
        Channel         = $Topic.Channel
    }
    $statuses = @("completed", "scheduled", "in review", "escalated", "waiting on evidence")
    $stages = Get-WorkflowStages -DocType $Topic.DocType
    for ($index = 0; $index -lt $stages.Count; $index++) {
        $workflowRows += [ordered]@{
            record_id      = "{0}-{1:D2}" -f $workflowId, ($index + 1)
            event_date     = $baseDate.AddDays(($index + 1) * $random.Next(1, 3)).ToString("yyyy-MM-dd")
            workflow_stage = $stages[$index]
            actor          = if ($index % 2 -eq 0) { $leadName } else { $reviewerName }
            status         = Get-RandomItem -Random $random -Items $statuses
            exception_flag = if ($random.NextDouble() -lt 0.2) { "yes" } else { "no" }
            note           = New-StageNote -Stage $stages[$index] -Context $workflowContext -Random $random
        }
    }
    $context.WorkflowRows = $workflowRows

    $decisions = @(
        "approved with standard controls",
        "approved with follow-up review",
        "held for clarification",
        "escalated to owner group",
        "closed without exception"
    )
    $caseRows = @()
    for ($index = 1; $index -le 3; $index++) {
        $caseRows += [ordered]@{
            case_id      = "{0}-CASE-{1:D2}" -f $workflowId, $index
            event_date   = $baseDate.AddDays($random.Next(2, 60)).ToString("yyyy-MM-dd")
            submitted_by = New-PersonName -Random $random
            status       = Get-RandomItem -Random $random -Items $statuses
            decision     = Get-RandomItem -Random $random -Items $decisions
            summary      = New-CaseSummary -Department $Department -Context $context -Random $random
            resolution   = "Owner group {0} documented the outcome in {1} after review by {2}." -f $Topic.Owner, $Topic.Channel, $reviewerName
        }
    }
    $context.ExampleCases = $caseRows

    $context.Faq = @(
        [ordered]@{
            question = "When should this request be escalated?"
            answer   = "Escalate when the request conflicts with {0}, requires cross-team approval from {1}, or is still unresolved after {2} business hours." -f $Topic.Keywords[0], $partnerTeam, $slaHours
        },
        [ordered]@{
            question = "What evidence should be recorded?"
            answer   = "Record the workflow ID {0}, the system of record {1}, the acting owner, and any notes tied to {2} or {3}." -f $workflowId, $system, $Topic.Keywords[0], $Topic.Keywords[1]
        },
        [ordered]@{
            question = "Who can approve exceptions?"
            answer   = "Exceptions are routed to {0} and then reviewed by {1} before the final decision is posted to {2}." -f $Topic.Owner, $reviewerName, $Topic.Channel
        }
    )

    return $context
}

function Render-Markdown {
    param([hashtable]$Context)

    $controls = ($Context.ControlPoints | ForEach-Object {
        "- {0}: {1}. {2}" -f $_["checkpoint"], $_["value"], $_["rationale"]
    }) -join [Environment]::NewLine
    $workflowLog = ($Context.WorkflowRows | ForEach-Object {
        "- {0} [{1}] {2} marked the item {3}. {4}" -f $_["event_date"], $_["workflow_stage"], $_["actor"], $_["status"], $_["note"]
    }) -join [Environment]::NewLine
    $cases = ($Context.ExampleCases | ForEach-Object {
        "- {0} on {1}: {2} Decision: {3}." -f $_["case_id"], $_["event_date"], $_["summary"], $_["decision"]
    }) -join [Environment]::NewLine
    $metrics = ($Context.MetricSnapshots | ForEach-Object {
        "- {0}: {1} ({2})" -f $_["name"], $_["value"], $_["trend"]
    }) -join [Environment]::NewLine
    $faq = ($Context.Faq | ForEach-Object {
        "### Q: {0}{1}{2}" -f $_["question"], [Environment]::NewLine, $_["answer"]
    }) -join ([Environment]::NewLine + [Environment]::NewLine)

    @"
# $($Context.Title)

Synthetic notice: every person, ticket, system combination, and date in this document is fabricated for testing.

- Document ID: $($Context.DocumentId)
- Department: $($Context.DepartmentLabel)
- Document type: $($Context.DocType)
- Audience: $($Context.Audience)
- Sensitivity: $($Context.Sensitivity)
- Effective date: $($Context.EffectiveDate)
- Next review: $($Context.ReviewDate)

## Guidance summary
$($Context.Body)

## Scenario
$($Context.Scenario)

## Control points
$controls

## Workflow log
$workflowLog

## Example cases
$cases

## Snapshot metrics
$metrics

## Frequently asked questions
$faq
"@
}

function Render-Text {
    param([hashtable]$Context)

    $metricLines = ($Context.MetricSnapshots | ForEach-Object {
        "- {0}: {1} ({2})" -f $_["name"], $_["value"], $_["trend"]
    }) -join [Environment]::NewLine
    $caseLines = ($Context.ExampleCases | ForEach-Object {
        "- {0} | {1} | {2}" -f $_["case_id"], $_["status"], $_["summary"]
    }) -join [Environment]::NewLine
    $faqLines = ($Context.Faq | ForEach-Object {
        "Q: {0}{1}A: {2}" -f $_["question"], [Environment]::NewLine, $_["answer"]
    }) -join ([Environment]::NewLine + [Environment]::NewLine)

    switch ($Context.DocType) {
        "runbook" {
            return @"
RUNBOOK HANDOFF
Title: $($Context.Title)
Synthetic notice: all identifiers and names in this note are fake.
Document ID: $($Context.DocumentId)

Situation:
$($Context.Scenario)

Current queue: $($Context.Queue)
Lead: $($Context.LeadName)
Backup reviewer: $($Context.ReviewerName)
Primary systems: $($Context.System), $($Context.SecondarySystem)

Next actions:
$caseLines

Escalate if the request remains unresolved after $($Context.SlaHours) business hours or if $($Context.Keywords[0]) controls conflict with $($Context.PartnerTeam).
"@
        }
        "policy" {
            return @"
POLICY MEMO
Title: $($Context.Title)
Synthetic notice: this memo uses fabricated people, systems, and timing.

Rule summary:
$($Context.Body)

What this policy controls:
- Owner group: $($Context.Owner)
- Audience: $($Context.Audience)
- Risk rating: $($Context.RiskRating)
- Review cadence: $($Context.ReviewCadence)

Evidence expected:
- Workflow ID $($Context.WorkflowId)
- System of record $($Context.System)
- Notes tied to $($Context.Keywords -join ", ")

Recent synthetic cases:
$caseLines
"@
        }
        "workflow" {
            return @"
WORKFLOW BRIEF
Title: $($Context.Title)
Synthetic notice: all requests in this brief are fictional examples.

Process summary:
$($Context.Scenario)

Path:
1. Intake in $($Context.System)
2. Triage by $($Context.Team)
3. Validation with $($Context.PartnerTeam)
4. Final decision posted to $($Context.Channel)

Representative cases:
$caseLines
"@
        }
        "faq" {
            return @"
FAQ EXTRACT
Title: $($Context.Title)
Synthetic notice: examples below are not real employee or business records.

$faqLines
"@
        }
        "report" {
            return @"
ANALYST SNAPSHOT
Title: $($Context.Title)
Synthetic notice: all values below are fabricated for demo purposes.

Operating summary:
$($Context.Body)

Metric snapshot:
$metricLines

Notable synthetic cases:
$caseLines
"@
        }
        "catalog" {
            return @"
REFERENCE ENTRY
Title: $($Context.Title)
Synthetic notice: this catalog entry is a fictional internal reference.

Owner group: $($Context.Owner)
Operating team: $($Context.Team)
Primary artifact: $($Context.Artifact)
Systems: $($Context.System), $($Context.SecondarySystem)
Channel: $($Context.Channel)

Summary:
$($Context.Scenario)
"@
        }
        default {
            return @"
FILLED SAMPLE TEMPLATE
Title: $($Context.Title)
Synthetic notice: all request details are fictional.

Request ID: $($Context.WorkflowId)
Prepared by: $($Context.RequestorName)
Reviewed by: $($Context.ReviewerName)
Business reason:
$($Context.Scenario)

Metric context:
$metricLines
"@
        }
    }
}

function Render-Html {
    param([hashtable]$Context)

    $controlList = ($Context.ControlPoints | ForEach-Object {
        "<li><strong>{0}</strong>: {1}. {2}</li>" -f [System.Net.WebUtility]::HtmlEncode($_["checkpoint"]), [System.Net.WebUtility]::HtmlEncode($_["value"]), [System.Net.WebUtility]::HtmlEncode($_["rationale"])
    }) -join ""
    $caseList = ($Context.ExampleCases | ForEach-Object {
        "<li><strong>{0}</strong> on {1}: {2}. Decision: {3}.</li>" -f [System.Net.WebUtility]::HtmlEncode($_["case_id"]), [System.Net.WebUtility]::HtmlEncode($_["event_date"]), [System.Net.WebUtility]::HtmlEncode($_["summary"]), [System.Net.WebUtility]::HtmlEncode($_["decision"])
    }) -join ""
    $faqList = ($Context.Faq | ForEach-Object {
        "<li><strong>{0}</strong><br>{1}</li>" -f [System.Net.WebUtility]::HtmlEncode($_["question"]), [System.Net.WebUtility]::HtmlEncode($_["answer"])
    }) -join ""

    @"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>$($Context.Title)</title>
  <style>
    body { font-family: Segoe UI, sans-serif; margin: 24px; color: #1f2937; }
        ul { padding-left: 20px; }
        li { margin-bottom: 8px; }
  </style>
</head>
<body>
  <h1>$($Context.Title)</h1>
  <p><em>Synthetic notice: every identifier, person, system combination, and date on this page is fictional.</em></p>
  <p><strong>Department:</strong> $($Context.DepartmentLabel)</p>
  <p><strong>Document type:</strong> $($Context.DocType)</p>
  <p><strong>Document ID:</strong> $($Context.DocumentId)</p>
  <p><strong>Audience:</strong> $($Context.Audience)</p>
  <p><strong>Sensitivity:</strong> $($Context.Sensitivity)</p>
  <h2>Guidance summary</h2>
  <p>$($Context.Body)</p>
  <h2>Scenario</h2>
  <p>$($Context.Scenario)</p>
  <h2>Control points</h2>
  <ul>$controlList</ul>
  <h2>Recent synthetic cases</h2>
  <ul>$caseList</ul>
  <h2>FAQ</h2>
  <ul>$faqList</ul>
</body>
</html>
"@
}

function Render-Json {
    param([hashtable]$Context)

    $payload = [ordered]@{
        title            = $Context.Title
        synthetic_notice = "All people, systems, identifiers, and dates in this object are synthetic."
        department       = $Context.Department
        doc_type         = $Context.DocType
        document_id      = $Context.DocumentId
        audience         = $Context.Audience
        sensitivity      = $Context.Sensitivity
        owner_group      = $Context.Owner
        review_cadence   = $Context.ReviewCadence
        effective_date   = $Context.EffectiveDate
        review_date      = $Context.ReviewDate
        workflow_id      = $Context.WorkflowId
        primary_channel  = $Context.Channel
        primary_team     = $Context.Team
        partner_team     = $Context.PartnerTeam
        primary_system   = $Context.System
        secondary_system = $Context.SecondarySystem
        artifact         = $Context.Artifact
        location         = $Context.Location
        workstream       = $Context.Workstream
        summary          = $Context.Body
        scenario         = $Context.Scenario
        metric_1         = "{0}: {1} ({2})" -f $Context.MetricSnapshots[0]["name"], $Context.MetricSnapshots[0]["value"], $Context.MetricSnapshots[0]["trend"]
        metric_2         = "{0}: {1} ({2})" -f $Context.MetricSnapshots[1]["name"], $Context.MetricSnapshots[1]["value"], $Context.MetricSnapshots[1]["trend"]
        faq_1            = "{0} {1}" -f $Context.Faq[0]["question"], $Context.Faq[0]["answer"]
        faq_2            = "{0} {1}" -f $Context.Faq[1]["question"], $Context.Faq[1]["answer"]
        example_case     = $Context.ExampleCases[0]["summary"]
    }

    return $payload | ConvertTo-Json -Depth 4
}

function Render-Csv {
    param([hashtable]$Context)

    $rows = foreach ($row in $Context.WorkflowRows) {
        [pscustomobject]@{
            record_id      = $row["record_id"]
            event_date     = $row["event_date"]
            department     = $Context.Department
            doc_type       = $Context.DocType
            team           = $Context.Team
            system         = $Context.System
            workflow_stage = $row["workflow_stage"]
            status         = $row["status"]
            channel        = $Context.Channel
        }
    }

    return ($rows | ConvertTo-Csv -NoTypeInformation) -join [Environment]::NewLine
}

$departmentTopics = @{
    engineering = @(
        @{ Title = "Engineering Deployment Guardrails"; DocType = "runbook"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Platform Reliability"; ReviewCadence = "Quarterly"; Channel = "eng-platform"; Keywords = @("deploy", "deployment", "release", "staging", "production"); Body = "Use staged deployment windows, confirm rollback readiness, and verify observability signals before closing the release." },
        @{ Title = "Incident Response and On-Call Handoff"; DocType = "runbook"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Site Reliability Engineering"; ReviewCadence = "Monthly"; Channel = "eng-incidents"; Keywords = @("incident", "runbook", "postmortem", "on-call", "rollback"); Body = "Every on-call handoff must summarize current risk, open mitigations, and the next decision point for production services." },
        @{ Title = "Service Ownership Matrix"; DocType = "catalog"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Architecture Council"; ReviewCadence = "Monthly"; Channel = "eng-architecture"; Keywords = @("microservice", "service ownership", "ownership matrix", "architecture", "repo"); Body = "Map each service to a primary owner, a backup owner, and the approving team for architecture-impacting changes." },
        @{ Title = "Repository Access Workflow"; DocType = "workflow"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Developer Experience"; ReviewCadence = "Quarterly"; Channel = "eng-devex"; Keywords = @("repository", "repo", "access", "engineering", "request"); Body = "Repository access requests require a business sponsor, team confirmation, and a documented expiry review for privileged roles." },
        @{ Title = "API Versioning Standard"; DocType = "policy"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Architecture Council"; ReviewCadence = "Semiannual"; Channel = "eng-api"; Keywords = @("api", "versioning", "standard", "release", "architecture"); Body = "Version customer-facing APIs deliberately, publish breaking-change notices early, and maintain deprecation windows aligned to support commitments." },
        @{ Title = "Architecture Review Intake"; DocType = "workflow"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Architecture Council"; ReviewCadence = "Monthly"; Channel = "eng-architecture"; Keywords = @("architecture", "review", "design", "engineering", "change"); Body = "Major design changes require a concise decision record, risk summary, dependency list, and rollback narrative before review." },
        @{ Title = "Secret Rotation Expectations"; DocType = "policy"; Audience = "engineering"; Sensitivity = "restricted"; Owner = "Security Engineering"; ReviewCadence = "Quarterly"; Channel = "eng-security"; Keywords = @("secret", "rotation", "production", "api key", "deployment"); Body = "Rotate privileged secrets on schedule, verify downstream consumers, and never expose raw credential values in tickets or chat tools." },
        @{ Title = "Production Change Request Checklist"; DocType = "template"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Platform Reliability"; ReviewCadence = "Quarterly"; Channel = "eng-platform"; Keywords = @("change", "request", "production", "deployment", "approval"); Body = "Production changes must capture blast radius, rollback plan, approvers, and post-release verification criteria." },
        @{ Title = "Staging Data Hygiene"; DocType = "policy"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Platform Reliability"; ReviewCadence = "Quarterly"; Channel = "eng-platform"; Keywords = @("staging", "deployment", "data", "engineering", "release"); Body = "Use representative but sanitized datasets in staging and document every exception granted for urgent troubleshooting." },
        @{ Title = "Engineering Onboarding Map"; DocType = "faq"; Audience = "engineering"; Sensitivity = "internal"; Owner = "Developer Experience"; ReviewCadence = "Monthly"; Channel = "eng-devex"; Keywords = @("onboarding", "engineering", "repo", "service ownership", "architecture"); Body = "New engineers should learn the service map, escalation paths, repo standards, and review expectations within the first two weeks." }
    )
    hr = @(
        @{ Title = "Performance Feedback Calibration"; DocType = "policy"; Audience = "managers"; Sensitivity = "restricted"; Owner = "People Operations"; ReviewCadence = "Quarterly"; Channel = "hr-calibration"; Keywords = @("performance", "feedback", "calibration", "manager", "compensation"); Body = "Managers should anchor feedback in observable outcomes, calibration evidence, and documented expectations rather than informal sentiment." },
        @{ Title = "Benefits Enrollment Guide"; DocType = "faq"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Benefits Team"; ReviewCadence = "Annual"; Channel = "hr-benefits"; Keywords = @("benefits", "employee", "open enrollment", "leave", "policy"); Body = "Employees should review eligibility windows, carrier changes, and dependent documentation requirements before enrollment deadlines." },
        @{ Title = "Leave and Time-Off Policy"; DocType = "policy"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "People Operations"; ReviewCadence = "Annual"; Channel = "hr-operations"; Keywords = @("leave", "policy", "employee", "benefits", "manager"); Body = "Time-off requests follow manager approval, coverage planning, and local payroll timing controls." },
        @{ Title = "Accommodation Request Workflow"; DocType = "workflow"; Audience = "all-employees"; Sensitivity = "restricted"; Owner = "Employee Relations"; ReviewCadence = "Semiannual"; Channel = "hr-er"; Keywords = @("accommodation", "employee", "hr", "request", "manager"); Body = "Accommodation requests are coordinated through HR, documented carefully, and reviewed only by personnel with a business need to know." },
        @{ Title = "New Hire Onboarding Checklist"; DocType = "runbook"; Audience = "managers"; Sensitivity = "internal"; Owner = "Talent Operations"; ReviewCadence = "Quarterly"; Channel = "hr-onboarding"; Keywords = @("onboarding", "new hire", "employee", "manager", "talent"); Body = "Managers must confirm job code, equipment, introductions, training, and first-month milestones before the start date." },
        @{ Title = "Manager Documentation Standards"; DocType = "policy"; Audience = "managers"; Sensitivity = "restricted"; Owner = "Employee Relations"; ReviewCadence = "Quarterly"; Channel = "hr-er"; Keywords = @("manager", "personnel", "feedback", "performance", "employee relations"); Body = "Manager notes should be factual, current, and appropriate for formal review if future HR action is needed." },
        @{ Title = "Compensation Review Timeline"; DocType = "report"; Audience = "managers"; Sensitivity = "restricted"; Owner = "Compensation"; ReviewCadence = "Annual"; Channel = "hr-compensation"; Keywords = @("compensation", "salary band", "manager", "performance", "calibration"); Body = "Compensation planning follows the annual cycle, calibration checkpoints, and budget guardrails communicated by People Operations." },
        @{ Title = "Employee Relations Escalation Paths"; DocType = "workflow"; Audience = "managers"; Sensitivity = "restricted"; Owner = "Employee Relations"; ReviewCadence = "Quarterly"; Channel = "hr-er"; Keywords = @("employee relations", "escalation", "hr", "manager", "disciplinary action"); Body = "Escalate conduct, retaliation, and workplace safety concerns through the designated ER process without delay." },
        @{ Title = "Learning Reimbursement Overview"; DocType = "faq"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "People Operations"; ReviewCadence = "Annual"; Channel = "hr-benefits"; Keywords = @("benefits", "reimbursement", "employee", "policy", "learning"); Body = "Learning reimbursement requests require pre-approval, completion evidence, and expense documentation within the stated reimbursement window." },
        @{ Title = "Offboarding Coordination"; DocType = "runbook"; Audience = "managers"; Sensitivity = "restricted"; Owner = "Talent Operations"; ReviewCadence = "Quarterly"; Channel = "hr-operations"; Keywords = @("employee", "offboarding", "manager", "personnel", "hr"); Body = "Coordinate departure communications, access removal, knowledge transfer, and final-pay timing through the approved offboarding workflow." }
    )
    it = @(
        @{ Title = "VPN Access and Troubleshooting"; DocType = "runbook"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Enterprise Access"; ReviewCadence = "Quarterly"; Channel = "it-access"; Keywords = @("vpn", "access", "troubleshooting", "identity", "device"); Body = "Verify device compliance first, then confirm identity provider status and regional gateway health before escalating VPN failures." },
        @{ Title = "Laptop Refresh Policy"; DocType = "policy"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Endpoint Services"; ReviewCadence = "Annual"; Channel = "it-endpoints"; Keywords = @("laptop", "device", "monitor", "eligibility", "policy"); Body = "Refresh eligibility depends on lifecycle age, business need, and hardware condition documented in the asset record." },
        @{ Title = "Password Reset and Account Unlock"; DocType = "faq"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Enterprise Access"; ReviewCadence = "Quarterly"; Channel = "it-access"; Keywords = @("password", "account unlock", "identity", "help desk", "device"); Body = "Users should prefer self-service flows first and contact the service desk only after completing identity verification steps." },
        @{ Title = "Workstation Enrollment Standard"; DocType = "runbook"; Audience = "it-support"; Sensitivity = "internal"; Owner = "Endpoint Services"; ReviewCadence = "Quarterly"; Channel = "it-endpoints"; Keywords = @("workstation", "device", "mdm", "identity", "wifi"); Body = "Enrollment requires device registration, security baseline checks, and confirmation that the workstation reaches management services." },
        @{ Title = "Software Catalog and Installation Workflow"; DocType = "catalog"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Desktop Engineering"; ReviewCadence = "Monthly"; Channel = "it-software"; Keywords = @("software installation", "catalog", "device", "request", "help desk"); Body = "Approved software requests should flow through the catalog, licensing review, and workstation compliance checks." },
        @{ Title = "Help Desk SLA Guide"; DocType = "report"; Audience = "it-support"; Sensitivity = "internal"; Owner = "Service Desk"; ReviewCadence = "Monthly"; Channel = "it-helpdesk"; Keywords = @("help desk", "service desk", "it support", "monitor", "identity"); Body = "Track response targets by queue, priority, and business impact so escalations remain predictable during peak periods." },
        @{ Title = "Wi-Fi Onboarding for Managed Devices"; DocType = "runbook"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Endpoint Services"; ReviewCadence = "Quarterly"; Channel = "it-endpoints"; Keywords = @("wifi", "workstation", "device", "identity", "laptop"); Body = "Managed devices should join corporate wireless networks only after certificate enrollment and endpoint compliance checks succeed." },
        @{ Title = "Security Incident Intake for IT"; DocType = "workflow"; Audience = "it-support"; Sensitivity = "restricted"; Owner = "Security Operations"; ReviewCadence = "Quarterly"; Channel = "it-security"; Keywords = @("security incident", "escalation", "it", "device", "identity"); Body = "Initial intake should capture time, affected assets, user impact, and containment actions before handing off to Security Operations." },
        @{ Title = "Monitor and Peripheral Replacement"; DocType = "faq"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Endpoint Services"; ReviewCadence = "Semiannual"; Channel = "it-endpoints"; Keywords = @("monitor", "device", "help desk", "request", "laptop"); Body = "Peripheral replacements require asset verification, business justification for upgrades, and stock confirmation from the service desk." },
        @{ Title = "Identity Access Baselines"; DocType = "policy"; Audience = "it-support"; Sensitivity = "restricted"; Owner = "Enterprise Access"; ReviewCadence = "Quarterly"; Channel = "it-access"; Keywords = @("identity", "account unlock", "device", "vpn", "admin access"); Body = "Privileged access changes require documented approval, expiry expectations, and a post-change review of affected groups." }
    )
    finance = @(
        @{ Title = "Expense Submission Workflow"; DocType = "workflow"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Finance Operations"; ReviewCadence = "Quarterly"; Channel = "finance-expenses"; Keywords = @("expense", "reimbursement", "workflow", "payment", "policy"); Body = "Expense submissions require receipts, business purpose, and coding accuracy before reimbursement can be approved." },
        @{ Title = "Invoice Approval Controls"; DocType = "policy"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "Accounts Payable"; ReviewCadence = "Quarterly"; Channel = "finance-ap"; Keywords = @("invoice approval", "payment", "approver", "vendor", "procurement"); Body = "Invoice approvals must match purchase authority, funding source, and vendor documentation before payment release." },
        @{ Title = "Vendor Onboarding Checklist"; DocType = "runbook"; Audience = "finance-approvers"; Sensitivity = "internal"; Owner = "Procurement Operations"; ReviewCadence = "Quarterly"; Channel = "finance-procurement"; Keywords = @("vendor", "procurement", "workflow", "request", "payment"); Body = "Collect tax forms, banking validations, sanctions checks, and legal approvals before activating a new vendor." },
        @{ Title = "Budget Planning and Forecast Review"; DocType = "report"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "FP&A"; ReviewCadence = "Monthly"; Channel = "finance-fpa"; Keywords = @("budget", "forecast", "report", "analysis", "budget owner"); Body = "Budget planning should reconcile approved headcount, vendor spend, and committed initiatives against the active forecast." },
        @{ Title = "Month-End Close Milestones"; DocType = "runbook"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "Controller"; ReviewCadence = "Monthly"; Channel = "finance-close"; Keywords = @("close", "journal entry", "report", "payment", "accrual"); Body = "Close activities follow a defined schedule for accruals, reconciliations, approvals, and exception reviews." },
        @{ Title = "Corporate Card Policy"; DocType = "policy"; Audience = "all-employees"; Sensitivity = "internal"; Owner = "Finance Operations"; ReviewCadence = "Annual"; Channel = "finance-expenses"; Keywords = @("corporate card", "policy", "expense", "reimbursement", "payment"); Body = "Cardholders must submit timely reconciliations, avoid personal spend, and escalate disputed charges immediately." },
        @{ Title = "Capital Request Template"; DocType = "template"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "FP&A"; ReviewCadence = "Quarterly"; Channel = "finance-fpa"; Keywords = @("capital expense", "budget", "approval", "forecast", "request"); Body = "Capital requests should describe business value, depreciation expectations, timing, and approval dependencies." },
        @{ Title = "Contractor Payment Controls"; DocType = "policy"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "Accounts Payable"; ReviewCadence = "Quarterly"; Channel = "finance-ap"; Keywords = @("payment", "contractor", "invoice", "approval", "vendor"); Body = "Contractor payments require approved statements of work, validated invoices, and manager sign-off tied to the budget owner." },
        @{ Title = "Budget Owner Matrix"; DocType = "catalog"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "FP&A"; ReviewCadence = "Monthly"; Channel = "finance-fpa"; Keywords = @("budget owner", "matrix", "catalog", "budget", "approver"); Body = "Maintain a current mapping of cost centers, budget owners, and delegated approvers for every active line of business." },
        @{ Title = "Blocked Payment Escalation"; DocType = "workflow"; Audience = "finance-approvers"; Sensitivity = "restricted"; Owner = "Accounts Payable"; ReviewCadence = "Monthly"; Channel = "finance-ap"; Keywords = @("payment", "escalation", "finance", "invoice approval", "vendor"); Body = "Escalate blocked payments with the invoice identifier, blocking reason, business impact, and target resolution date." }
    )
}

if (Test-Path -LiteralPath $RootPath) {
    Get-ChildItem -LiteralPath $RootPath -Force | Remove-Item -Recurse -Force
}

Ensure-Directory -Path $RootPath

foreach ($department in $departmentTopics.Keys) {
    $departmentPath = Join-Path $RootPath $department
    Ensure-Directory -Path $departmentPath

    $topics = $departmentTopics[$department]

    $markdownTopics = $topics[0..5]
    $textTopics = $topics[6..9]
    $jsonTopics = $topics[0..3]
    $csvTopics = $topics[4..7]
    $htmlTopics = $topics[8..9]

    $documents = @()

    foreach ($topic in $markdownTopics) {
        $context = New-SyntheticContext -Department $department -Topic $topic -Format "md"
        $documents += [pscustomobject]@{ Format = "md"; Topic = $topic; Content = (Render-Markdown -Context $context) }
    }
    foreach ($topic in $textTopics) {
        $context = New-SyntheticContext -Department $department -Topic $topic -Format "txt"
        $documents += [pscustomobject]@{ Format = "txt"; Topic = $topic; Content = (Render-Text -Context $context) }
    }
    foreach ($topic in $jsonTopics) {
        $context = New-SyntheticContext -Department $department -Topic $topic -Format "json"
        $documents += [pscustomobject]@{ Format = "json"; Topic = $topic; Content = (Render-Json -Context $context) }
    }
    foreach ($topic in $csvTopics) {
        $context = New-SyntheticContext -Department $department -Topic $topic -Format "csv"
        $documents += [pscustomobject]@{ Format = "csv"; Topic = $topic; Content = (Render-Csv -Context $context) }
    }
    foreach ($topic in $htmlTopics) {
        $context = New-SyntheticContext -Department $department -Topic $topic -Format "html"
        $documents += [pscustomobject]@{ Format = "html"; Topic = $topic; Content = (Render-Html -Context $context) }
    }

    $sequence = 1
    foreach ($document in $documents) {
        $slug = ConvertTo-Slug -Value $document.Topic.Title
        $fileName = "{0:D2}-{1}.{2}" -f $sequence, $slug, $document.Format
        $filePath = Join-Path $departmentPath $fileName
        [System.IO.File]::WriteAllText($filePath, $document.Content, $utf8NoBom)

        $metadata = @{
            audience   = $document.Topic.Audience
            department = $department
            doc_type   = $document.Topic.DocType
        }
        Write-MetadataSidecar -FilePath $filePath -Metadata $metadata
        $sequence += 1
    }
}

$allFiles = Get-ChildItem -Path $RootPath -Recurse -File
$contentFiles = @($allFiles | Where-Object { $_.Name -notlike "*.metadata.json" })
$metadataFiles = @($allFiles | Where-Object { $_.Name -like "*.metadata.json" })
$summary = $contentFiles | Group-Object Extension | Sort-Object Name | ForEach-Object {
    "{0}: {1}" -f $_.Name, $_.Count
}

Write-Host "Seed corpus regenerated at $RootPath"
Write-Host "Variant: $Variant"
Write-Host "Content documents: $($contentFiles.Count)"
Write-Host "Metadata sidecars: $($metadataFiles.Count)"
Write-Host ($summary -join [Environment]::NewLine)
