# RDF field validation

Run these optional checks from the Haxall root with the current pods built,
`fan` on your path and the Xeto `sys` library available.

    python -m pip install pyshacl
    python src/test/testXeto/test-rdf/test_shacl.py

The script exports a fresh schema from `fields.xeto` and runs pySHACL with
RDFS inference. The Turtle examples include invalid input that a typed
instance exporter may reject before validation.
