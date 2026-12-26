//! What a call brings along, read with one sentence for what is missing.

use serde_json::Value;

pub struct Params {
    pub method: String,
    values: Value,
}

impl Params {
    pub fn new(method: &str, values: Value) -> Self {
        Self {
            method: method.into(),
            values,
        }
    }

    pub fn get(&self, name: &str) -> &Value {
        &self.values[name]
    }

    pub fn need(&self, name: &str) -> Result<&str, String> {
        self.values[name]
            .as_str()
            .ok_or_else(|| format!("{} needs {name}", self.method))
    }

    /// Everything but these: they stand in the path of the request
    pub fn without(&self, names: &[&str]) -> Value {
        let mut rest = self.values.clone();
        if let Some(o) = rest.as_object_mut() {
            o.retain(|k, _| !names.contains(&k.as_str()));
        }
        rest
    }

    /// Those of these that are given, for the query of a request
    pub fn query(&self, names: &[&'static str]) -> Vec<(&'static str, String)> {
        names
            .iter()
            .filter_map(|k| match self.get(k) {
                Value::String(v) if !v.is_empty() => Some((*k, v.clone())),
                Value::Number(n) => Some((*k, n.to_string())),
                Value::Bool(b) => Some((*k, b.to_string())),
                _ => None,
            })
            .collect()
    }
}
