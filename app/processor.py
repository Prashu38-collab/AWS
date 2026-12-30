import csv
import io


def process_csv(file_content: bytes) -> tuple[bytes, int, int]:

    try:
        text = file_content.decode("utf-8-sig")

    except UnicodeDecodeError:
        raise ValueError("CSV must use UTF-8 encoding.")

    reader = csv.reader(io.StringIO(text))

    try:
        headers = next(reader)

    except StopIteration:
        raise ValueError("CSV file is empty.")

    headers = [header.strip() for header in headers]

    if not headers:
        raise ValueError("CSV headers are missing.")

    if any(not header for header in headers):
        raise ValueError("CSV contains an empty column name.")

    if len(headers) != len(set(headers)):
        raise ValueError("CSV contains duplicate column names.")

    cleaned_rows = []
    total_rows = 0

    try:
        for row in reader:

            total_rows += 1

            if len(row) != len(headers):
                raise ValueError(
                    f"Invalid CSV structure at data row {total_rows}."
                )

            cleaned_row = [value.strip() for value in row]

            # Remove completely empty rows
            if not any(cleaned_row):
                continue

            cleaned_rows.append(cleaned_row)

    except csv.Error:
        raise ValueError("CSV file contains invalid formatting.")

    output = io.StringIO()

    writer = csv.writer(output)

    writer.writerow(headers)

    writer.writerows(cleaned_rows)

    processed_content = output.getvalue().encode("utf-8")

    return processed_content, total_rows, len(cleaned_rows)
