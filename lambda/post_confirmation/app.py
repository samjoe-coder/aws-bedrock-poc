from __future__ import annotations

import json
import logging
import os
from typing import Any

import boto3


LOGGER = logging.getLogger()
LOGGER.setLevel(logging.INFO)

ALLOWED_DEPARTMENTS = set(json.loads(os.environ["ALLOWED_DEPARTMENTS"]))
cognito_idp = boto3.client("cognito-idp")


def normalize_requested_departments(raw_value: str | None) -> list[str]:
    if not raw_value:
        return []

    values = [value.strip().lower() for value in raw_value.split(",")]
    unique = sorted({value for value in values if value in ALLOWED_DEPARTMENTS})
    return unique


def handler(event: dict[str, Any], _context: Any) -> dict[str, Any]:
    trigger_source = event.get("triggerSource", "")
    if not trigger_source.startswith("PostConfirmation_"):
        return event

    user_pool_id = event["userPoolId"]
    username = event["userName"]
    attributes = event.get("request", {}).get("userAttributes", {})
    departments = normalize_requested_departments(attributes.get("custom:requested_depts"))

    for department in departments:
        LOGGER.info("Adding user %s to department group %s", username, department)
        cognito_idp.admin_add_user_to_group(
            GroupName=department,
            Username=username,
            UserPoolId=user_pool_id,
        )

    return event
