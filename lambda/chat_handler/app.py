from __future__ import annotations

import json
import logging
import os
from datetime import datetime
from typing import Any

import boto3

from shared.rag import build_generation_prompt, extract_retrieval_text, extract_source_uri


LOGGER = logging.getLogger()
LOGGER.setLevel(logging.INFO)

bedrock_agent = boto3.client("bedrock-agent")
bedrock_agent_runtime = boto3.client("bedrock-agent-runtime")
bedrock_runtime = boto3.client("bedrock-runtime")

DEPARTMENTS = json.loads(os.environ["DEPARTMENTS"])
DEPARTMENT_LABELS = json.loads(os.environ["DEPARTMENT_LABELS"])
DEPARTMENT_HINTS = json.loads(os.environ["DEPARTMENT_HINTS"])
DOC_TYPE_HINTS = json.loads(os.environ["DOC_TYPE_HINTS"])
AUDIENCE_HINTS = json.loads(os.environ["AUDIENCE_HINTS"])
SENSITIVE_KEYWORDS = json.loads(os.environ["SENSITIVE_KEYWORDS"])

KNOWLEDGE_BASE_DATA_SOURCE_ID = os.environ["KNOWLEDGE_BASE_DATA_SOURCE_ID"]
KNOWLEDGE_BASE_FALLBACK_RESULT_COUNT = int(os.environ["KNOWLEDGE_BASE_FALLBACK_RESULT_COUNT"])
KNOWLEDGE_BASE_ID = os.environ["KNOWLEDGE_BASE_ID"]
KNOWLEDGE_BASE_RESULT_COUNT = int(os.environ["KNOWLEDGE_BASE_RESULT_COUNT"])
MIN_RELEVANCE_SCORE = float(os.environ["MIN_RELEVANCE_SCORE"])
GENERATION_MODEL_ID = os.environ["GENERATION_MODEL_ID"]
RESPONSE_MAX_TOKENS = int(os.environ["RESPONSE_MAX_TOKENS"])
RESTRICTED_MESSAGE = os.environ["RESTRICTED_MESSAGE"]
SAFE_UNAVAILABLE_MESSAGE = os.environ["SAFE_UNAVAILABLE_MESSAGE"]

GENERIC_GREETINGS = {
    "good afternoon",
    "good evening",
    "good morning",
    "hello",
    "hey",
    "hi",
}


def response(status_code: int, payload: dict[str, Any]) -> dict[str, Any]:
    return {
        "statusCode": status_code,
        "headers": {
            "Access-Control-Allow-Headers": "Authorization, Content-Type",
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Origin": "*",
            "Content-Type": "application/json",
        },
        "body": json.dumps(payload),
    }


def normalize_groups(raw_groups: Any) -> list[str]:
    if isinstance(raw_groups, list):
        values = raw_groups
    elif isinstance(raw_groups, str):
        stripped = raw_groups.strip()
        if stripped.startswith("["):
            try:
                parsed = json.loads(stripped)
                values = parsed if isinstance(parsed, list) else [raw_groups]
            except json.JSONDecodeError:
                values = stripped.split(",")
        else:
            values = stripped.split(",") if stripped else []
    else:
        values = []

    return sorted({value.strip().lower() for value in values if value and value.strip()})


def extract_allowed_departments(claims: dict[str, Any]) -> list[str]:
    departments = {
        department
        for department in normalize_groups(claims.get("cognito:groups"))
        if department in DEPARTMENTS
    }

    departments.update(
        department
        for department in normalize_groups(claims.get("custom:requested_depts"))
        if department in DEPARTMENTS
    )

    return sorted(departments)


def keyword_restricted_department(question: str, allowed_departments: list[str]) -> str | None:
    normalized_question = question.lower()
    for department, keywords in SENSITIVE_KEYWORDS.items():
        if department in allowed_departments:
            continue

        if any(keyword in normalized_question for keyword in keywords):
            return department

    return None


def normalize_text(value: str) -> str:
    return " ".join(value.lower().replace("/", " ").replace("-", " ").split())


def match_terms(question: str, catalog: dict[str, list[str]]) -> tuple[dict[str, int], dict[str, list[str]]]:
    normalized = normalize_text(question)
    scores: dict[str, int] = {}
    matches: dict[str, list[str]] = {}

    for key, terms in catalog.items():
        matched = [term for term in terms if term in normalized]
        if matched:
            scores[key] = len(matched)
            matches[key] = matched

    return scores, matches


def top_match(scores: dict[str, int]) -> tuple[str | None, int, int]:
    if not scores:
        return None, 0, 0

    ordered = sorted(scores.items(), key=lambda item: item[1], reverse=True)
    best_key, best_score = ordered[0]
    second_score = ordered[1][1] if len(ordered) > 1 else 0
    return best_key, best_score, second_score


def classify_question(question: str, allowed_departments: list[str]) -> dict[str, Any]:
    normalized_question = question.strip().lower()
    if normalized_question in GENERIC_GREETINGS:
        return {
            "audience": None,
            "confidence": 1.0,
            "department": None,
            "docType": None,
            "fallbackApplied": False,
            "routeMode": "greeting",
            "source": "greeting",
            "topicKeywords": [],
        }

    department_scores, department_matches = match_terms(question, DEPARTMENT_HINTS)
    doc_type_scores, _doc_type_matches = match_terms(question, DOC_TYPE_HINTS)
    audience_scores, _audience_matches = match_terms(question, AUDIENCE_HINTS)

    department, best_score, second_score = top_match(department_scores)
    doc_type, _, _ = top_match(doc_type_scores)
    audience, _, _ = top_match(audience_scores)

    requested_department = None
    confidence = 0.0
    if department and (best_score >= 2 or (best_score == 1 and second_score == 0 and len(question) >= 18)):
        requested_department = department
        confidence = 0.95 if best_score >= 2 else 0.72

    candidate_departments = [requested_department] if requested_department else allowed_departments
    topic_keywords: list[str] = []
    for candidate in candidate_departments:
        if candidate and department_matches.get(candidate):
            topic_keywords = department_matches[candidate][:3]
            break

    route_mode = "all-authorized"
    if requested_department:
        route_mode = "requested-department"
    elif len(allowed_departments) == 1:
        route_mode = "single-authorized-department"

    return {
        "audience": audience,
        "confidence": round(confidence, 2),
        "department": requested_department,
        "departmentScores": department_scores,
        "docType": doc_type,
        "fallbackApplied": False,
        "routeMode": route_mode,
        "source": "metadata-routing",
        "topicKeywords": topic_keywords,
    }


def build_department_filter(departments: list[str]) -> dict[str, Any]:
    if len(departments) == 1:
        return {"equals": {"key": "department", "value": departments[0]}}
    return {"in": {"key": "department", "value": departments}}


def combine_filters(filters: list[dict[str, Any]]) -> dict[str, Any]:
    if len(filters) == 1:
        return filters[0]
    return {"andAll": filters}


def build_retrieval_filter(
    allowed_departments: list[str],
    classification: dict[str, Any],
    include_soft_filters: bool,
) -> dict[str, Any]:
    selected_department = classification.get("department")
    scoped_departments = [selected_department] if selected_department in allowed_departments else allowed_departments

    filters: list[dict[str, Any]] = [build_department_filter(scoped_departments)]

    if include_soft_filters and classification.get("docType"):
        filters.append({"equals": {"key": "doc_type", "value": classification["docType"]}})

    if include_soft_filters and classification.get("audience"):
        filters.append({"equals": {"key": "audience", "value": classification["audience"]}})

    return combine_filters(filters)


def retrieval_filter_mode(classification: dict[str, Any], include_soft_filters: bool) -> str:
    if not include_soft_filters:
        return "department-only"
    if classification.get("docType") or classification.get("audience"):
        return "department-plus-metadata"
    return "department-only"


def normalize_passages(results: list[dict[str, Any]]) -> list[dict[str, Any]]:
    passages: list[dict[str, Any]] = []
    for result in results:
        text = extract_retrieval_text(result.get("content") or {}).strip()
        if not text:
            continue

        metadata = result.get("metadata") or {}
        source = extract_source_uri(result.get("location") or {})
        title = str(metadata.get("title") or source.rsplit("/", 1)[-1] or "knowledge-result")
        department = str(metadata.get("department") or "unknown")
        passages.append(
            {
                "audience": str(metadata.get("audience") or "unspecified"),
                "content": text,
                "department": department,
                "doc_type": str(metadata.get("doc_type") or "knowledge-note"),
                "score": round(float(result.get("score") or 0.0), 4),
                "source": source,
                "title": title,
            }
        )

    passages.sort(key=lambda value: value["score"], reverse=True)
    return passages


def retrieve_passages(question: str, retrieval_filter: dict[str, Any], number_of_results: int) -> list[dict[str, Any]]:
    result = bedrock_agent_runtime.retrieve(
        knowledgeBaseId=KNOWLEDGE_BASE_ID,
        retrievalConfiguration={
            "vectorSearchConfiguration": {
                "filter": retrieval_filter,
                "numberOfResults": number_of_results,
            }
        },
        retrievalQuery={
            "text": question,
        },
    )

    return normalize_passages(result.get("retrievalResults") or [])


def select_passages(question: str, allowed_departments: list[str], classification: dict[str, Any]) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    primary_filter = build_retrieval_filter(allowed_departments, classification, include_soft_filters=True)
    primary_results = retrieve_passages(question, primary_filter, KNOWLEDGE_BASE_RESULT_COUNT)
    strong_primary = [passage for passage in primary_results if passage["score"] >= MIN_RELEVANCE_SCORE]

    classification["retrievalFilterMode"] = retrieval_filter_mode(classification, include_soft_filters=True)
    if strong_primary:
        return strong_primary[:4], classification

    fallback_filter = build_retrieval_filter(allowed_departments, classification, include_soft_filters=False)
    if fallback_filter == primary_filter:
        return [], classification

    classification["fallbackApplied"] = True
    classification["retrievalFilterMode"] = retrieval_filter_mode(classification, include_soft_filters=False)
    fallback_results = retrieve_passages(question, fallback_filter, KNOWLEDGE_BASE_FALLBACK_RESULT_COUNT)
    strong_fallback = [passage for passage in fallback_results if passage["score"] >= MIN_RELEVANCE_SCORE]
    return strong_fallback[:4], classification


def generate_answer(question: str, allowed_departments: list[str], passages: list[dict[str, Any]]) -> tuple[str, dict[str, Any]]:
    prompt = build_generation_prompt(
        allowed_departments=allowed_departments,
        department_labels=DEPARTMENT_LABELS,
        passages=passages,
        question=question,
    )

    result = bedrock_runtime.converse(
        modelId=GENERATION_MODEL_ID,
        system=[
            {
                "text": "You are an internal department-scoped assistant. Never invent facts, policies, or personal records. Only answer from the retrieved context."
            }
        ],
        messages=[
            {
                "role": "user",
                "content": [{"text": prompt}],
            }
        ],
        inferenceConfig={
            "maxTokens": RESPONSE_MAX_TOKENS,
            "temperature": 0.1,
        },
    )

    content = result.get("output", {}).get("message", {}).get("content", [])
    answer = "\n".join(block.get("text", "") for block in content if block.get("text")).strip()
    return answer or SAFE_UNAVAILABLE_MESSAGE, result.get("usage", {})


def restricted_payload(allowed_departments: list[str], requested_department: str | None, reason: str) -> dict[str, Any]:
    return {
        "answer": RESTRICTED_MESSAGE,
        "authorizedDepartments": allowed_departments,
        "requestedDepartment": requested_department,
        "status": "restricted",
        "why": reason,
    }


def unavailable_payload(allowed_departments: list[str], classification: dict[str, Any]) -> dict[str, Any]:
    return {
        "answer": SAFE_UNAVAILABLE_MESSAGE,
        "authorizedDepartments": allowed_departments,
        "classification": classification,
        "status": "unavailable",
    }


def iso_or_none(value: Any) -> str | None:
    if isinstance(value, datetime):
        return value.isoformat()
    return None


def health_payload() -> dict[str, Any]:
    try:
        result = bedrock_agent.list_ingestion_jobs(
            dataSourceId=KNOWLEDGE_BASE_DATA_SOURCE_ID,
            knowledgeBaseId=KNOWLEDGE_BASE_ID,
            maxResults=1,
            sortBy={"attribute": "STARTED_AT", "order": "DESCENDING"},
        )
    except Exception as exc:  # noqa: BLE001
        LOGGER.exception("Knowledge base health check failed")
        return {
            "message": f"Knowledge base health check failed: {exc}",
            "ready": False,
            "service": "department-knowledge-chatbot",
            "status": "UNKNOWN",
        }

    summaries = result.get("ingestionJobSummaries") or []
    if not summaries:
        return {
            "message": "Knowledge base sync has not reported a data source ingestion job yet.",
            "ready": False,
            "service": "department-knowledge-chatbot",
            "status": "PENDING",
        }

    latest = summaries[0]
    status = latest.get("status", "UNKNOWN")
    statistics = latest.get("statistics") or {}
    failed_documents = int(statistics.get("numberOfDocumentsFailed", 0))
    payload = {
        "dataSourceId": KNOWLEDGE_BASE_DATA_SOURCE_ID,
        "knowledgeBaseId": KNOWLEDGE_BASE_ID,
        "ready": status == "COMPLETE" and failed_documents == 0,
        "service": "department-knowledge-chatbot",
        "startedAt": iso_or_none(latest.get("startedAt")),
        "statistics": statistics,
        "status": status,
        "updatedAt": iso_or_none(latest.get("updatedAt")),
    }

    def attach_failure_reasons() -> None:
        if not latest.get("ingestionJobId"):
            return

        details = bedrock_agent.get_ingestion_job(
            dataSourceId=KNOWLEDGE_BASE_DATA_SOURCE_ID,
            ingestionJobId=latest["ingestionJobId"],
            knowledgeBaseId=KNOWLEDGE_BASE_ID,
        )
        payload["failureReasons"] = details.get("ingestionJob", {}).get("failureReasons") or []

    if status == "COMPLETE":
        if failed_documents > 0:
            attach_failure_reasons()
            payload["message"] = f"Knowledge base sync completed with {failed_documents} failed documents."
            return payload

        payload["message"] = "Knowledge base synced and ready."
        return payload

    if status == "FAILED":
        attach_failure_reasons()
        payload["message"] = "Knowledge base sync failed."
        return payload

    payload["message"] = "Knowledge base sync is still in progress."
    return payload


def greeting_payload(allowed_departments: list[str]) -> dict[str, Any]:
    scope = ", ".join(DEPARTMENT_LABELS.get(value, value.title()) for value in allowed_departments)
    return {
        "answer": f"Hello. I can answer questions using only your authorized department knowledge: {scope}.",
        "authorizedDepartments": allowed_departments,
        "classification": {
            "confidence": 1.0,
            "routeMode": "greeting",
            "source": "greeting",
        },
        "citations": [],
        "model": GENERATION_MODEL_ID,
        "status": "answered",
        "usage": {},
    }


def handler(event: dict[str, Any], _context: Any) -> dict[str, Any]:
    try:
        route_key = event.get("routeKey")

        if route_key == "GET /health":
            return response(200, health_payload())

        if route_key != "POST /chat":
            return response(405, {"message": "Unsupported route."})

        body = json.loads(event.get("body") or "{}")
        question = str(body.get("question", "")).strip()

        if not question:
            return response(400, {"message": "The question field is required."})

        claims = event.get("requestContext", {}).get("authorizer", {}).get("jwt", {}).get("claims", {})
        allowed_departments = extract_allowed_departments(claims)

        if not allowed_departments:
            return response(200, restricted_payload([], None, "no-department-membership"))

        classification = classify_question(question, allowed_departments)
        if classification.get("source") == "greeting":
            return response(200, greeting_payload(allowed_departments))

        keyword_block = keyword_restricted_department(question, allowed_departments)
        if keyword_block:
            return response(200, restricted_payload(allowed_departments, keyword_block, "sensitive-keyword-guard"))

        requested_department = classification.get("department")
        if requested_department and requested_department not in allowed_departments:
            return response(200, restricted_payload(allowed_departments, requested_department, "requested-department-outside-authorization"))

        passages, updated_classification = select_passages(question, allowed_departments, classification)
        if not passages:
            return response(200, unavailable_payload(allowed_departments, updated_classification))

        answer, usage = generate_answer(question, allowed_departments, passages)
        citations = [
            {
                "docType": passage["doc_type"],
                "score": passage["score"],
                "similarity": passage["score"],
                "source": passage["source"],
                "title": passage["title"],
            }
            for passage in passages
        ]

        response_department = requested_department if requested_department in allowed_departments else None
        if response_department is None and len({passage['department'] for passage in passages}) == 1:
            response_department = passages[0]["department"]

        return response(
            200,
            {
                "answer": answer,
                "authorizedDepartments": allowed_departments,
                "citations": citations,
                "classification": updated_classification,
                "department": response_department,
                "model": GENERATION_MODEL_ID,
                "status": "answered",
                "usage": usage,
            },
        )
    except Exception as exc:  # noqa: BLE001
        LOGGER.exception("Chat request failed")
        return response(
            500,
            {
                "message": f"Chat processing failed: {exc}",
                "status": "error",
            },
        )
