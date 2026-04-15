from __future__ import annotations

from typing import Any


def extract_retrieval_text(content: dict[str, Any]) -> str:
    if not content:
        return ""

    if content.get("text"):
        return str(content["text"]).strip()

    if content.get("audio", {}).get("transcription"):
        return str(content["audio"]["transcription"]).strip()

    if content.get("video", {}).get("summary"):
        return str(content["video"]["summary"]).strip()

    rows = content.get("row") or []
    if rows:
        return "\n".join(
            f"{row.get('columnName', 'column')}: {row.get('columnValue', '')}".strip()
            for row in rows
            if row.get("columnValue") is not None
        ).strip()

    return ""


def extract_source_uri(location: dict[str, Any]) -> str:
    if not location:
        return "unknown"

    if location.get("s3Location", {}).get("uri"):
        return str(location["s3Location"]["uri"])
    if location.get("webLocation", {}).get("url"):
        return str(location["webLocation"]["url"])
    if location.get("sqlLocation", {}).get("query"):
        return str(location["sqlLocation"]["query"])
    if location.get("confluenceLocation", {}).get("url"):
        return str(location["confluenceLocation"]["url"])
    if location.get("sharePointLocation", {}).get("url"):
        return str(location["sharePointLocation"]["url"])
    if location.get("salesforceLocation", {}).get("url"):
        return str(location["salesforceLocation"]["url"])
    if location.get("kendraDocumentLocation", {}).get("uri"):
        return str(location["kendraDocumentLocation"]["uri"])
    if location.get("customDocumentLocation", {}).get("id"):
        return str(location["customDocumentLocation"]["id"])
    return str(location.get("type", "unknown"))


def build_generation_prompt(
    question: str,
    allowed_departments: list[str],
    department_labels: dict[str, str],
    passages: list[dict[str, Any]],
) -> str:
    scope = ", ".join(department_labels.get(value, value.title()) for value in allowed_departments)
    context_blocks = []

    for index, passage in enumerate(passages, start=1):
        context_blocks.append(
            "\n".join(
                [
                    f"[{index}] Title: {passage['title']}",
                    f"Department: {department_labels.get(passage['department'], passage['department'].title())}",
                    f"Source: {passage['source']}",
                    f"Document type: {passage['doc_type']}",
                    f"Audience: {passage.get('audience', 'unspecified')}",
                    f"Content:\n{passage['content']}",
                ]
            )
        )

    return "\n\n".join(
        [
            f"Authorized department scope: {scope}",
            "Use only the retrieved context below. If the answer is not directly supported by the context, say that you could not find accessible information for the request.",
            "Cite sources inline with square brackets such as [1] or [2].",
            f"User question: {question}",
            "Retrieved context:",
            "\n\n".join(context_blocks),
        ]
    )
