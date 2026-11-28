.PHONY: setup data build report demo investigate clean

setup:
	pip install -r requirements.txt

data:
	python scripts/generate_data.py

build:
	dbt build

report:
	python scripts/recon_report.py

# Full run: generate data, build and test every model, print the go-live report.
demo: data build report

# Reproduce the original discrepancy: rebuild WITHOUT the manual history rows.
investigate: data
	dbt run --vars '{include_manual_corrections: false}'
	-python scripts/recon_report.py
	-dbt test --select recon_stock_change_vs_legacy --vars '{include_manual_corrections: false}'

clean:
	rm -rf data target logs
