import importlib.util
import pathlib
import unittest
from unittest import mock

FACT_SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "files" / "zerotier.fact.py"


def load_fact_script():
    spec = importlib.util.spec_from_file_location("zerotier_fact", FACT_SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class CliResolutionTest(unittest.TestCase):
    def setUp(self):
        self.fact_script = load_fact_script()

    def test_macos_uses_absolute_cli_path(self):
        with mock.patch.object(self.fact_script.sys, "platform", "darwin"):
            self.assertEqual(self.fact_script.resolve_cli(), "/usr/local/bin/zerotier-cli")

    def test_linux_uses_cli_from_path(self):
        with mock.patch.object(self.fact_script.sys, "platform", "linux"):
            self.assertEqual(self.fact_script.resolve_cli(), "zerotier-cli")

    def test_node_id_command_uses_resolved_cli(self):
        with mock.patch.object(self.fact_script.sys, "platform", "darwin"), mock.patch.object(
            self.fact_script, "call_zerotier", return_value={"address": "abc"}
        ) as call_zerotier:
            self.assertEqual(self.fact_script.get_node_id(), "abc")
        call_zerotier.assert_called_once_with(["/usr/local/bin/zerotier-cli", "-j", "info"])


if __name__ == "__main__":
    unittest.main()
