//! Documents and bills in words, for the command.

use serde_json::Value;

fn text<'a>(value: &'a Value, or: &'a str) -> &'a str {
    value.as_str().filter(|text| !text.is_empty()).unwrap_or(or)
}

/// "Bike shop, CHF 120.00, due 2026-12-30": one document in a line, its number first.
pub fn line(document: &Value) -> String {
    let title = text(&document["title"], "Without a title");
    let mut parts = vec![text(&document["from"], title).to_owned()];
    let bill = &document["bill"];
    if bill.is_object() {
        if let Some(amount) = bill["amount"].as_str() {
            parts.push(format!("{} {amount}", text(&bill["currency"], "CHF")));
        }
        parts.push(standing(bill));
    } else if parts[0] != title {
        parts.push(title.to_owned());
    }
    if !document["look"].is_null() {
        parts.push("needs a look".into());
    }
    format!("{:>5}  {}", document["id"].to_string(), parts.join(", "))
}

/// How a bill stands: when it is due, or that it is paid and where that was ticked.
fn standing(bill: &Value) -> String {
    match (bill["paid"] == true, bill["paid_from"].as_str()) {
        (true, Some("phone")) => "paid on the phone".into(),
        (true, Some("pc")) => "paid on the PC".into(),
        (true, _) => "paid".into(),
        (false, _) => match bill["due"].as_str() {
            Some(due) => format!("due {due}"),
            None => "no due date".into(),
        },
    }
}

/// Why this is not the newest, if it is not: "No connection to the homelab. This is from …"
pub fn old(answer: &Value) -> Option<String> {
    let why = answer["error"]["text"].as_str()?;
    Some(match answer["at"].as_str() {
        Some(at) => format!("{why} This is from {at}."),
        None => why.to_owned(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_bill_says_what_it_costs_and_how_it_stands() {
        let mut bill = json!({ "id": 12, "title": "Bill 20417", "from": "Bike shop", "look": null,
            "bill": { "amount": "120.00", "currency": "CHF", "due": "2026-12-30", "paid": false } });
        assert_eq!(line(&bill), "   12  Bike shop, CHF 120.00, due 2026-12-30");
        bill["bill"]["paid"] = json!(true);
        bill["bill"]["paid_from"] = json!("phone");
        assert!(line(&bill).ends_with("paid on the phone"));
        let letter = json!({ "id": 3, "title": "Policy", "from": null, "bill": null,
            "look": { "why": "kind" } });
        assert_eq!(line(&letter), "    3  Policy, needs a look");
    }
}
