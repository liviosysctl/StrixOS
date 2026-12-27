//! Who signed in. Authelia leaves the name out of its token, so the service is asked for it.

use super::{Session, lock};
use crate::Lab;

impl Session {
    /// The token the name is missing for.
    fn nameless(&self) -> Option<String> {
        let state = lock(&self.state);
        let tokens = state.tokens.as_ref()?;
        tokens.user.is_empty().then(|| tokens.access.clone())
    }

    /// Writes down who signed in; false when it is not that sign-in any more.
    fn name(&self, access: &str, name: &str) -> bool {
        let mut state = lock(&self.state);
        if !state.holds(access) {
            return false;
        }
        let Some(mut tokens) = state.tokens.clone() else {
            return false;
        };
        name.clone_into(&mut tokens.user);
        state.unsealed = !self.seal(&tokens);
        state.tokens = Some(tokens);
        true
    }
}

impl Lab {
    /// Asks once for each sign-in, when the service has just answered something else. After a
    /// renewal in between it is asked for with the next first page.
    pub(crate) async fn learn_name(&self) {
        let Some(access) = self.session.nameless() else {
            return;
        };
        if let Ok(me) = self.get("/api/me").await
            && let Some(name) = me["name"].as_str()
            && self.session.name(&access, name)
        {
            self.tell_account();
        }
    }
}
