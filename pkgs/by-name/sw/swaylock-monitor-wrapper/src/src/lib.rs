mod outputs;

use std::collections::BTreeMap;
use std::ffi::OsString;
use std::path::PathBuf;

pub use outputs::{discover_outputs, Output};

pub fn image_arguments(images: &BTreeMap<String, PathBuf>, outputs: &[Output]) -> Vec<OsString> {
    let mut resolved = BTreeMap::new();
    for (selector, image) in images {
        if selector == "default" {
            resolved.insert(String::new(), image);
        } else {
            for output in outputs
                .iter()
                .filter(|output| output.enabled && output.matches(selector))
            {
                resolved.insert(output.name.clone(), image);
            }
        }
    }
    resolved
        .into_iter()
        .flat_map(|(name, image)| {
            let mut value = OsString::from(name);
            if !value.is_empty() {
                value.push(":");
            }
            value.push(image);
            [OsString::from("--image"), value]
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn outputs() -> Vec<Output> {
        serde_json::from_str(include_str!("../tests/fixtures/outputs.json")).unwrap()
    }

    #[test]
    fn serials_select_distinct_connectors_and_disconnected_selectors_are_ignored() {
        let images = BTreeMap::from([
            ("Acme Panel SERIAL-A".into(), PathBuf::from("/images/left")),
            ("Acme Panel SERIAL-B".into(), PathBuf::from("/images/right")),
            (
                "Disconnected Panel SERIAL-C".into(),
                PathBuf::from("/images/absent"),
            ),
            ("default".into(), PathBuf::from("/images/default")),
        ]);
        assert_eq!(
            image_arguments(&images, &outputs()),
            [
                "--image",
                "/images/default",
                "--image",
                "DP-2:/images/left",
                "--image",
                "DP-3:/images/right",
            ]
            .map(OsString::from)
        );
    }

    #[test]
    fn connector_and_description_aliases_resolve_without_duplicate_arguments() {
        let images = BTreeMap::from([
            ("DP-2".into(), PathBuf::from("/images/left")),
            ("Acme - Panel - DP-2".into(), PathBuf::from("/images/left")),
            ("Acme Panel SERIAL-A".into(), PathBuf::from("/images/left")),
        ]);
        assert_eq!(
            image_arguments(&images, &outputs()),
            ["--image", "DP-2:/images/left"].map(OsString::from)
        );
    }

    #[test]
    fn composite_matching_requires_all_metadata_and_does_not_match_bare_serial() {
        let mut output = outputs().remove(0);
        assert!(!output.matches("SERIAL-A"));
        assert!(!output.matches("acme Panel SERIAL-A"));
        output.serial = None;
        assert!(!output.matches("Acme Panel SERIAL-A"));
        assert!(output.matches("DP-2"));
        assert!(output.matches("Acme - Panel - DP-2"));
    }

    #[test]
    fn swapped_connectors_follow_the_serial_instead_of_the_previous_port() {
        let mut outputs = outputs();
        outputs[0].name = "DP-3".into();
        outputs[1].name = "DP-2".into();
        let images = BTreeMap::from([
            ("Acme Panel SERIAL-A".into(), PathBuf::from("/images/left")),
            ("Acme Panel SERIAL-B".into(), PathBuf::from("/images/right")),
        ]);
        assert_eq!(
            image_arguments(&images, &outputs),
            [
                "--image",
                "DP-2:/images/right",
                "--image",
                "DP-3:/images/left"
            ]
            .map(OsString::from)
        );
    }

    #[test]
    fn disabled_outputs_do_not_receive_images() {
        let mut outputs = outputs();
        outputs[0].enabled = false;
        let images =
            BTreeMap::from([("Acme Panel SERIAL-A".into(), PathBuf::from("/images/left"))]);
        assert!(image_arguments(&images, &outputs).is_empty());
    }
}
