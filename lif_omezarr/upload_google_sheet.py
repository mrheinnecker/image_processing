#!/usr/bin/env python3
import argparse
import csv
from pathlib import Path

import gspread


def main():
    parser = argparse.ArgumentParser(
        description="Replace a Google Sheets worksheet with a TSV collection table."
    )
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--google-key", required=True, type=Path)
    parser.add_argument("--sheet-url", required=True)
    parser.add_argument("--sheet-name", default="collection_table")
    args = parser.parse_args()

    with args.input.open(newline="", encoding="utf-8") as handle:
        rows = list(csv.reader(handle, delimiter="\t"))
    if not rows:
        raise ValueError(f"Collection table is empty: {args.input}")

    client = gspread.service_account(filename=str(args.google_key))
    spreadsheet = client.open_by_url(args.sheet_url)
    try:
        worksheet = spreadsheet.worksheet(args.sheet_name)
        worksheet.clear()
        worksheet.resize(rows=len(rows), cols=max(map(len, rows)))
    except gspread.WorksheetNotFound:
        worksheet = spreadsheet.add_worksheet(
            title=args.sheet_name,
            rows=len(rows),
            cols=max(map(len, rows)),
        )
    worksheet.update(rows, "A1", value_input_option="RAW")


if __name__ == "__main__":
    main()
