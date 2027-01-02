"""Sends problems to Sentry, which emails Steve. Does nothing without SENTRY_DSN, and never stops a lookup.

Sentry emails once per problem, when it's new, when it comes back after being resolved, or when it spikes.
"""
import datetime, os, threading, time

MONITOR = "car-lookups"                 # the check-in Sentry expects every minute
AGAIN_AFTER = 3600                      # the same problem is sent at most once an hour, so a loop can't use up the month's quota
_on, _sent, _lock = [False], {}, threading.Lock()
PROD = "nlugowdxamlfrfyfygjd"


def start(dsn, database_url):
    if not dsn: return False
    try:
        import sentry_sdk
        # Local variables hold the keys, so they are never sent. Breadcrumbs would hold the addresses of every download.
        sentry_sdk.init(dsn=dsn, environment="production" if PROD in database_url else "development", max_breadcrumbs=0, auto_enabling_integrations=False,
                        data_collection={"user_info": False, "stack_frame_variables": False, "http_bodies": []}, server_name="lookup-worker")
        _on[0] = True
    except Exception as e: print(f"alerts are off: {e!r}"[:200], flush=True)
    return _on[0]


def problem(name, level="error", error=None, daily=False, per="", **details):
    """name says what went wrong and groups the alert, so keep cars and numbers in the details.
    daily: a new alert each day. per: a new alert for each of these, such as each car."""
    if not _on[0]: return
    try:
        import sentry_sdk
        group = ["lookup-worker", name] + [per] * bool(per) + ([datetime.date.today().isoformat()] if daily else [])
        with _lock:
            if time.time() - _sent.get(name + per, -AGAIN_AFTER) < AGAIN_AFTER: return
            _sent[name + per] = time.time()
        with sentry_sdk.new_scope() as scope:
            scope.fingerprint = group; scope.set_level(level); scope.set_tag("feature", "schedule")
            scope.set_context("details", {k: str(v)[:500] for k, v in details.items()} | ({"error": repr(error)[:500]} if error else {}))
            title = f"{name}: {per}" if per else name
            if error is None: sentry_sdk.capture_message(title)
            else: scope.add_event_processor(_titled(title)); sentry_sdk.capture_exception(error)
    except Exception as e: print(f"alert not sent: {e!r}"[:200], flush=True)


def _titled(title):
    """Sentry titles an exception by its type, so put what went wrong there. The real type is in the details."""
    def change(event, _):
        event["exception"]["values"][-1]["type"] = title
        return event
    return change


def alive():
    """Says the service is running. Sentry alerts when this stops for 5 minutes."""
    if not _on[0]: return
    try:
        from sentry_sdk.crons import capture_checkin
        capture_checkin(monitor_slug=MONITOR, status="ok", monitor_config={"schedule": {"type": "interval", "value": 1, "unit": "minute"},
                        "checkin_margin": 5, "max_runtime": 5, "failure_issue_threshold": 1, "recovery_threshold": 1})
    except Exception as e: print(f"check-in not sent: {e!r}"[:200], flush=True)


def flush(seconds=3):
    if not _on[0]: return
    try:
        import sentry_sdk
        sentry_sdk.flush(timeout=seconds)
    except Exception: pass
