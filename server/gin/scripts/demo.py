"""Use only with the loopback addresses and credentials in config.example.json."""
import hashlib
import hmac
import json
import time
import uuid
from urllib.request import Request, urlopen

API = "http://127.0.0.1:8180"
PAY = "http://127.0.0.1:8181"


def request(base, path, body=None, signed=False):
    raw = None if body is None else json.dumps(body).encode()
    headers = {"Content-Type": "application/json", "Authorization": "Bearer local-alice"}
    if signed:
        headers["X-Mock-Signature"] = hmac.digest(b"local-demo-only", raw, "sha256").hex()
    with urlopen(Request(base + path, data=raw, headers=headers), timeout=5) as response:
        return json.load(response)["data"]


def main():
    print("可售商品", request(API, "/plans"))
    # Reuse a single subscription on repeat runs.
    purchase = {"payToken": "local-demo-fixture", "productNo": "demo-month"}
    sub = request(API, "/purchase", purchase)["subscriptionId"]
    now = int(time.time() * 1000)
    event = dict(userId=1001, productNo="demo-month", productId="local.demo-month",
                 comboId=1, platform=2, payType=6, orderType=3, trial=False, status=2)
    for label, start, end, status in [
        ("开通", now - 1000, now + 60000, 2),
        ("续费", now, now + 120000, 2),
        ("退款", now, now + 120000, 5),
    ]:
        if status != 5:
            event["billOrderId"] = uuid.uuid4().hex
        event.update(startAt=start, endAt=end, status=status)
        request(PAY, "/local/subscriptions/" + sub + "/event", event, signed=True)
        request(API, "/callbacks/subscription", event, signed=True)
        print(label, request(API, "/me/membership?refresh=1"))


if __name__ == "__main__":
    main()
