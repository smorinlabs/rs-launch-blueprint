//! Optional OS keychain [`CredentialStore`] implementation backed by `keyring-core`.
//!
//! Compiled only when the root crate's `keychain` feature is enabled. Uses
//! `apple-native-keyring-store` on macOS/iOS and `zbus-secret-service-keyring-store` (pure-Rust
//! crypto) on other Unix targets.

use std::fmt;
use std::sync::Arc;

use keyring_core::Entry;
use keyring_core::api::CredentialStoreApi;
use rs_launch_blueprint_core::{AuthError, CredentialStore, CredentialWarning, Token};
use zeroize::Zeroizing;

/// OS-keychain-backed [`CredentialStore`].
#[derive(Clone)]
pub struct KeychainCredentialStore {
    store: Arc<keyring_core::CredentialStore>,
    service: String,
    user: String,
}

impl fmt::Debug for KeychainCredentialStore {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("KeychainCredentialStore")
            .field("service", &self.service)
            .field("user", &self.user)
            .finish_non_exhaustive()
    }
}

impl KeychainCredentialStore {
    /// Construct a [`KeychainCredentialStore`] backed by a concrete `keyring-core` store
    /// (crate-private so `keyring_core` types do not leak into the public API).
    #[must_use]
    pub(crate) fn with_store<S>(
        store: Arc<S>,
        service: impl Into<String>,
        user: impl Into<String>,
    ) -> Self
    where
        S: CredentialStoreApi + Send + Sync + 'static,
    {
        let erased: Arc<keyring_core::CredentialStore> = store;
        Self {
            store: erased,
            service: service.into(),
            user: user.into(),
        }
    }

    /// Construct a [`KeychainCredentialStore`] backed by the target platform's native keychain.
    ///
    /// # Errors
    ///
    /// Returns [`AuthError::StoreUnavailable`] if the platform keychain backend cannot be
    /// initialized or is unsupported on the current target.
    pub fn native(service: impl Into<String>, user: impl Into<String>) -> Result<Self, AuthError> {
        #[cfg(any(target_os = "macos", target_os = "ios"))]
        {
            let store = apple_native_keyring_store::keychain::Store::new().map_err(|err| {
                AuthError::StoreUnavailable {
                    detail: format!("failed to initialize Apple Keychain store: {err}"),
                    source: Some(Box::new(err)),
                }
            })?;
            Ok(Self::with_store(store, service, user))
        }

        #[cfg(all(unix, not(any(target_os = "macos", target_os = "ios"))))]
        {
            let store = zbus_secret_service_keyring_store::Store::new().map_err(|err| {
                AuthError::StoreUnavailable {
                    detail: format!("failed to initialize Secret Service store: {err}"),
                    source: Some(Box::new(err)),
                }
            })?;
            Ok(Self::with_store(store, service, user))
        }

        #[cfg(not(unix))]
        {
            let _ = (service, user);
            Err(AuthError::StoreUnavailable {
                detail: "no native keychain store is configured for this target".to_owned(),
                source: None,
            })
        }
    }

    fn entry(&self) -> Result<Entry, AuthError> {
        Entry::new_in_store(&self.store, &self.service, &self.user).map_err(|err| {
            AuthError::StoreUnavailable {
                detail: format!("keychain entry initialization failed: {err}"),
                source: Some(Box::new(err)),
            }
        })
    }
}

impl CredentialStore for KeychainCredentialStore {
    fn load(&self) -> Result<(Option<Token>, Vec<CredentialWarning>), AuthError> {
        let entry = self.entry()?;
        match entry.get_password() {
            Ok(secret) => {
                let secret = Zeroizing::new(secret);
                let trimmed = secret.trim_end_matches(['\r', '\n']);
                let token = (!trimmed.is_empty()).then(|| Token::new(trimmed));
                Ok((token, Vec::new()))
            }
            Err(keyring_core::Error::NoEntry) => Ok((None, Vec::new())),
            Err(err) => Err(AuthError::StoreUnavailable {
                detail: format!("failed to read credential from keychain: {err}"),
                source: Some(Box::new(err)),
            }),
        }
    }

    fn save(&self, token: &Token) -> Result<(), AuthError> {
        let entry = self.entry()?;
        entry
            .set_password(token.expose_secret())
            .map_err(|err| AuthError::StoreUnavailable {
                detail: format!("failed to store credential in keychain: {err}"),
                source: Some(Box::new(err)),
            })
    }

    fn delete(&self) -> Result<bool, AuthError> {
        let entry = self.entry()?;
        match entry.delete_credential() {
            Ok(()) => Ok(true),
            Err(keyring_core::Error::NoEntry) => Ok(false),
            Err(err) => Err(AuthError::StoreUnavailable {
                detail: format!("failed to delete credential from keychain: {err}"),
                source: Some(Box::new(err)),
            }),
        }
    }
}

#[cfg(test)]
mod tests {
    use std::error::Error as _;
    use std::sync::Arc;

    use rs_launch_blueprint_core::{AuthError, CredentialStore, Token};

    use super::KeychainCredentialStore;

    #[test]
    fn keychain_store_round_trips_and_surfaces_backend_errors_with_source() {
        let backend = keyring_core::mock::Store::new().expect("mock keyring store");
        let store = KeychainCredentialStore::with_store(
            Arc::clone(&backend),
            "rs-launch-blueprint-test",
            "contract-user",
        );
        let cloned = store.clone();
        assert!(format!("{cloned:?}").contains("KeychainCredentialStore"));

        assert!(store.load().expect("empty load").0.is_none());
        assert!(!store.delete().expect("delete missing"));

        store.save(&Token::new("keychain-tok-9999")).expect("save");
        let (loaded, warnings) = store.load().expect("load");
        assert!(warnings.is_empty());
        assert_eq!(loaded.expect("token").expose_secret(), "keychain-tok-9999");
        assert!(store.delete().expect("delete existing"));
        assert!(store.load().expect("after delete").0.is_none());

        // Verify backend failures surface as AuthError::StoreUnavailable with underlying source.
        let erased: Arc<keyring_core::CredentialStore> = backend;
        let entry =
            keyring_core::Entry::new_in_store(&erased, "rs-launch-blueprint-test", "contract-user")
                .expect("entry in mock store");
        let mock_cred = entry
            .as_any()
            .downcast_ref::<keyring_core::mock::Cred>()
            .expect("downcast mock cred");

        mock_cred.set_error(keyring_core::Error::Invalid(
            "backend".to_owned(),
            "load failed".to_owned(),
        ));
        let load_err = store.load().expect_err("load should fail");
        assert!(matches!(load_err, AuthError::StoreUnavailable { .. }));
        assert!(load_err.source().is_some());

        mock_cred.set_error(keyring_core::Error::Invalid(
            "backend".to_owned(),
            "save failed".to_owned(),
        ));
        let save_err = store.save(&Token::new("x")).expect_err("save should fail");
        assert!(matches!(save_err, AuthError::StoreUnavailable { .. }));
        assert!(save_err.source().is_some());

        mock_cred.set_error(keyring_core::Error::Invalid(
            "backend".to_owned(),
            "delete failed".to_owned(),
        ));
        let del_err = store.delete().expect_err("delete should fail");
        assert!(matches!(del_err, AuthError::StoreUnavailable { .. }));
        assert!(del_err.source().is_some());
    }
}
