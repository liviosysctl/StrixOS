//! What a call brings along, read with one sentence for what is missing.

use serde_json::Value;

pub struct Params {
    pub method: String,
    /// Which connection asks: what a client started ends with it
    pub client: u64,
    values: Value,
}

impl Params {
    pub fn new(method: &str, client: u64, values: Value) -> Self {
        Self {
            method: method.into(),
            client,
            values,
        }
    }

    pub fn get(&self, name: &str) -> &Value {
        &self.values[name]
    }

    pub fn text(&self, name: &str) -> Option<&str> {
        self.values[name].as_str()
    }

    pub fn need(&self, name: &str) -> Result<&str, String> {
        self.text(name)
            .ok_or_else(|| format!("{} needs {name}", self.method))
    }

    pub fn number(&self, name: &str) -> Result<i64, String> {
        self.values[name]
            .as_i64()
            .ok_or_else(|| format!("{} needs {name}", self.method))
    }

    pub fn yes(&self, name: &str) -> bool {
        self.values[name] == true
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
