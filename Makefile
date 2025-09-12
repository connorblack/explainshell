tests:
	pytest tests/ explainshell/ --doctest-modules

serve:
	python runserver.py

.PHONY: tests
