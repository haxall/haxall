"""Validate small RDF examples against freshly exported Haxall shapes."""

import subprocess
import tempfile
import unittest
from pathlib import Path

from pyshacl import validate
from rdflib import Graph, Namespace, OWL, RDF, RDFS

HERE = Path(__file__).resolve().parent


class FieldTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "schema.ttl"
            subprocess.run(["fan", HERE / "ExportShapes.fan", HERE / "fields.xeto", path],
                           check=True)
            cls.schema = Graph().parse(path)
        ontology = cls.schema.value(predicate=RDF.type, object=OWL.Ontology)
        sys = dict(cls.schema.namespaces())["sys"]
        cls.ex = Namespace(f"{ontology}#")
        cls.prefixes = f"""
            @prefix ex: <{ontology}#> .
            @prefix sys: <{sys}> .
            @prefix tag: <http://xeto.dev/rdf/tag#> .
            @prefix xetoRdf: <http://xeto.dev/rdf#> .
        """

    def check(self, spec, fields, expected):
        with self.subTest(spec=spec, fields=fields):
            record = f"ex:rec a sys:Entity, ex:{spec} ; sys:spec ex:{spec} ; {fields} ."
            data = Graph().parse(data=self.prefixes + record, format="turtle")
            conforms, _, report = validate(data, shacl_graph=self.schema,
                                           ont_graph=self.schema, inference="rdfs")
            self.assertEqual(conforms, expected, report)

    def test_optional_fields(self):
        self.check("Sample", "", True)
        self.check("Sample", "ex:Sample.age 18 ; ex:Sample.enabled true ; ex:Sample.friend ex:rec", True)
        self.check("Sample", "xetoRdf:hasMarker tag:extra", True)
        for name in ["age", "enabled", "friend"]:
            self.check("Sample", f"xetoRdf:hasMarker tag:{name}", False)

    def test_global(self):
        for spec in ["Person", "Child"]:
            self.check(spec, "", True)
            self.check(spec, "ex:Person.height 300e0", True)
            self.check(spec, "ex:Person.height 999e0", False)
        self.check("Adult", "ex:Adult.height 180e0", True)
        self.check("Adult", "ex:Adult.height 119e0", False)

    def test_mixin_global(self):
        self.check("Sample", 'ex:Entity.serial "ABC"', True)
        self.check("Sample", "ex:Entity.serial true", False)

    def test_marker_items(self):
        self.check("Flags", "ex:Flags.marks (xetoRdf:markerValue xetoRdf:markerValue)", True)
        self.check("Flags", 'ex:Flags.marks (xetoRdf:markerValue "bad")', False)

    def test_union_fields(self):
        self.check("Email", "", True)
        self.check("Contact", 'ex:Contact.label "work"', True)
        self.check("Contact", "", False)

    def test_choice(self):
        self.check("Machine", "ex:Machine.mode ex:AutoMode", True)
        self.check("Machine", "ex:Machine.mode ex:AutoMode, ex:ManualMode", False)

    def test_query_slots(self):
        # The stored Ref can point to a record outside the Query's result type.
        self.check("Start", "ex:Start.next ex:rec", True)
        self.check("Start", "", False)
        member = self.ex["Start.required.wanted"]
        self.assertIn((member, RDFS.subClassOf, self.ex.Node), self.schema)


if __name__ == "__main__":
    unittest.main()
