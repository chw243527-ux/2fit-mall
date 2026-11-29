from pathlib import Path
from copy import copy
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Border, Side, Alignment, Protection
from openpyxl.worksheet.datavalidation import DataValidation
from openpyxl.utils import get_column_letter

OUT = Path(__file__).resolve().parents[1] / "assets" / "group_order_forms"
OUT.mkdir(parents=True, exist_ok=True)

NAVY = "163A5F"
SKY = "D9EEF9"
YELLOW = "FFF2CC"
BLUE = "DDEBF7"
GRAY = "E7E6E6"
WHITE = "FFFFFF"
DARK = "1F1F1F"
THIN = Side(style="thin", color="B7C9D6")
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)

SIZES = ["성인 XS", "성인 S", "성인 M", "성인 L", "성인 XL", "성인 XXL", "성인 XXXL", "주니어 J-XXS", "주니어 J-XS", "주니어 J-S", "주니어 J-M", "주니어 J-L", "주니어 J-XL", "주니어 J-2XL"]
LENGTHS = ["숏사각", "2.5부", "3부", "5부", "9부"]
YESNO = ["선택", "추가", "미추가"]


def set_cell(ws, cell, value=None, *, fill=None, bold=False, color=DARK, size=10, wrap=True, align="left"):
    c = ws[cell]
    c.value = value
    c.font = Font(name="맑은 고딕", size=size, bold=bold, color=color)
    c.alignment = Alignment(horizontal=align, vertical="center", wrap_text=wrap)
    c.border = BORDER
    if fill:
        c.fill = PatternFill("solid", fgColor=fill)
    return c


def merge_title(ws, row, title, end_col=8):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=end_col)
    c = ws.cell(row, 1, title)
    c.font = Font(name="맑은 고딕", size=15, bold=True, color=WHITE)
    c.fill = PatternFill("solid", fgColor=NAVY)
    c.alignment = Alignment(horizontal="center", vertical="center")
    c.border = BORDER
    for col in range(2, end_col + 1):
        ws.cell(row, col).fill = PatternFill("solid", fgColor=NAVY)
        ws.cell(row, col).border = BORDER
    ws.row_dimensions[row].height = 28


def add_dropdown(ws, cell_range, values, title="선택"):
    dv = DataValidation(type="list", formula1='"' + ",".join(values) + '"', allow_blank=True)
    dv.error = "목록에서 선택해 주세요."
    dv.errorTitle = "입력 확인"
    dv.prompt = "목록에서 선택하거나 안내에 따라 입력하세요."
    dv.promptTitle = title
    ws.add_data_validation(dv)
    dv.add(cell_range)


def setup_ws(ws, title, subtitle):
    ws.sheet_view.showGridLines = False
    ws.page_setup.orientation = "landscape"
    ws.page_setup.fitToWidth = 1
    ws.page_setup.fitToHeight = 0
    ws.sheet_properties.pageSetUpPr.fitToPage = True
    ws.page_margins.left = 0.25
    ws.page_margins.right = 0.25
    ws.page_margins.top = 0.35
    ws.page_margins.bottom = 0.35
    widths = {"A": 22, "B": 16, "C": 16, "D": 16, "E": 20, "F": 18, "G": 18, "H": 18, "I": 18, "J": 20}
    for col, width in widths.items():
        ws.column_dimensions[col].width = width
    merge_title(ws, 1, title, 10)
    ws.merge_cells("A2:J2")
    set_cell(ws, "A2", subtitle, fill=SKY, size=10)
    ws["A2"].alignment = Alignment(wrap_text=True, vertical="center")
    ws.row_dimensions[2].height = 34
    ws.freeze_panes = "A5"


def add_basic(ws, row=4):
    pairs = [("상품명", "상품번호"), ("팀명", "담당자"), ("연락처", "이메일")]
    for offset, (left, right) in enumerate(pairs):
        r = row + offset
        set_cell(ws, f"A{r}", left, fill=GRAY, bold=True)
        set_cell(ws, f"B{r}", "", fill=YELLOW)
        set_cell(ws, f"D{r}", right, fill=GRAY, bold=True)
        set_cell(ws, f"E{r}", "", fill=YELLOW)
    address_row = row + 3
    set_cell(ws, f"A{address_row}", "배송지", fill=GRAY, bold=True)
    ws.merge_cells(start_row=address_row, start_column=2, end_row=address_row, end_column=10)
    set_cell(ws, f"B{address_row}", "", fill=YELLOW)
    ws.row_dimensions[address_row].height = 52
    total_row = row + 4
    set_cell(ws, f"A{total_row}", "총 주문 수량", fill=GRAY, bold=True)
    set_cell(ws, f"B{total_row}", "", fill=BLUE, bold=True, align="center")
    requirement_row = total_row + 1
    set_cell(ws, f"A{requirement_row}", "디자인 요구사항", fill=GRAY, bold=True)
    ws.merge_cells(start_row=requirement_row, start_column=2, end_row=requirement_row, end_column=10)
    set_cell(ws, f"B{requirement_row}", "", fill=YELLOW)
    ws.row_dimensions[requirement_row].height = 72
    return requirement_row + 2, f"B{total_row}"


def add_size_reference_table(ws, row):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=10)
    set_cell(ws, f"A{row}", "참고용 사이즈표", fill=NAVY, bold=True, color=WHITE)
    headers = ["구분", "사이즈", "가슴(cm)", "허리(cm)", "엉덩이(cm)", "키 권장(cm)", "", "", "", ""]
    for col, h in enumerate(headers, 1):
        set_cell(ws, f"{get_column_letter(col)}{row+1}", h, fill=BLUE, bold=True, align="center")
    reference = [
        ("성인", "XS", "판매자 문의", "판매자 문의", "판매자 문의", "판매자 문의"),
        ("성인", "S", "84~88", "64~68", "88~92", "160~165"),
        ("성인", "M", "88~92", "68~72", "92~96", "165~170"),
        ("성인", "L", "92~96", "72~76", "96~100", "170~175"),
        ("성인", "XL", "96~100", "76~80", "100~104", "175~180"),
        ("성인", "XXL", "100~104", "80~84", "104~108", "180~185"),
        ("성인", "XXXL", "104~108", "84~88", "108~112", "185+"),
        ("주니어", "J-XXS", "68~72", "52~56", "72~76", "120~130"),
        ("주니어", "J-XS", "72~76", "56~60", "76~80", "130~140"),
        ("주니어", "J-S", "76~80", "60~64", "80~84", "140~150"),
        ("주니어", "J-M", "80~84", "64~68", "84~88", "150~155"),
        ("주니어", "J-L", "84~88", "68~72", "88~92", "155~165"),
        ("주니어", "J-XL", "88~92", "72~76", "92~96", "165~170"),
        ("주니어", "J-2XL", "92~96", "76~80", "96~100", "170+"),
    ]
    for index, values in enumerate(reference, row + 2):
        for col, value in enumerate(values, 1):
            set_cell(ws, f"{get_column_letter(col)}{index}", value, fill=GRAY, align="center")
        for col in range(7, 11):
            set_cell(ws, f"{get_column_letter(col)}{index}", "", fill=WHITE)
    return row + 17


def add_common_size_section(ws, row, allow_names, label="사이즈별 주문 수량"):
    row = add_size_reference_table(ws, row)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=10)
    set_cell(ws, f"A{row}", label, fill=NAVY, bold=True, color=WHITE)
    headers = ["사이즈", "남", "여", "총수량", "개인 이름", "개인 번호", "평소 착용 사이즈", "키(cm)", "몸무게(kg)", "비고"]
    for col, h in enumerate(headers, 1):
        set_cell(ws, f"{get_column_letter(col)}{row+1}", h, fill=BLUE, bold=True, align="center")
    start = row + 2
    for idx, size in enumerate(SIZES):
        r = start + idx
        set_cell(ws, f"A{r}", size, fill=GRAY)
        set_cell(ws, f"B{r}", "", fill=YELLOW, align="center")
        set_cell(ws, f"C{r}", "", fill=YELLOW, align="center")
        set_cell(ws, f"D{r}", f"=SUM(B{r}:C{r})", fill=BLUE, align="center")
        set_cell(ws, f"E{r}", "", fill=YELLOW if allow_names else GRAY)
        set_cell(ws, f"F{r}", "", fill=YELLOW if allow_names else GRAY)
        set_cell(ws, f"G{r}", "", fill=YELLOW)
        set_cell(ws, f"H{r}", "", fill=YELLOW)
        set_cell(ws, f"I{r}", "", fill=YELLOW)
        set_cell(ws, f"J{r}", "", fill=YELLOW)
    custom = start + len(SIZES) + 1
    custom_headers = ["사이즈표 외", "남", "여", "총수량", "평소 착용 사이즈", "키(cm)", "몸무게(kg)", "개인 이름", "개인 번호", "비고"]
    for col, h in enumerate(custom_headers, 1):
        set_cell(ws, f"{get_column_letter(col)}{custom}", h, fill=YELLOW, bold=True, align="center")
    custom_input = custom + 1
    custom_last = custom_input + 4
    for input_index in range(custom_input, custom_last + 1):
        set_cell(ws, f"A{input_index}", f"직접 입력 {input_index - custom_input + 1}", fill=YELLOW)
        set_cell(ws, f"B{input_index}", "", fill=YELLOW)
        set_cell(ws, f"C{input_index}", "", fill=YELLOW)
        set_cell(ws, f"D{input_index}", f"=SUM(B{input_index}:C{input_index})", fill=BLUE, align="center")
        for col in range(5, 11):
            set_cell(ws, f"{get_column_letter(col)}{input_index}", "", fill=YELLOW)
    note = custom_last + 1
    ws.merge_cells(start_row=note, start_column=1, end_row=note, end_column=10)
    set_cell(ws, f"A{note}", "사이즈표에 없는 사이즈는 별도 입력하고 평소 입는 사이즈·키·몸무게를 작성하세요.", fill=YELLOW, bold=True)
    ws.row_dimensions[note].height = 28
    total = note + 2
    set_cell(ws, f"A{total}", "사이즈별 총수량", fill=GRAY, bold=True)
    ws.merge_cells(start_row=total, start_column=2, end_row=total, end_column=3)
    set_cell(ws, f"B{total}", f"=SUM(D{start}:D{custom_last})", fill=BLUE, bold=True, align="center")
    ws.merge_cells(start_row=total, start_column=4, end_row=total, end_column=10)
    set_cell(ws, f"D{total}", "남·녀 수량과 사이즈표 외 직접 입력 수량을 자동 합산합니다.", fill=SKY)
    return total + 2, f"B{total}"


def add_payment_summary(ws, row, quantity_cell):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=10)
    set_cell(ws, f"A{row}", "결제 금액 자동 계산", fill=NAVY, bold=True, color=WHITE)
    labels = [("개수", quantity_cell), ("단가", ""), ("배송비", ""), ("총 결제금액", "")]
    cells = ["A", "C", "E", "H"]
    values = ["B", "D", "F", "J"]
    for (label, value), label_col, value_col in zip(labels, cells, values):
        set_cell(ws, f"{label_col}{row+1}", label, fill=GRAY, bold=True, align="center")
        if label == "개수":
            set_cell(ws, f"{value_col}{row+1}", f"={quantity_cell}", fill=BLUE, bold=True, align="center")
        elif label == "총 결제금액":
            set_cell(ws, f"{value_col}{row+1}", f"=IFERROR(B{row+1}*D{row+1}+F{row+1},0)", fill=BLUE, bold=True, align="center")
        else:
            set_cell(ws, f"{value_col}{row+1}", "", fill=YELLOW, align="center")
    ws.merge_cells(start_row=row+2, start_column=1, end_row=row+2, end_column=10)
    set_cell(ws, f"A{row+2}", "단가와 배송비를 입력하면 총 결제금액이 자동 계산됩니다.", fill=SKY)
    return row + 4


def add_guide(ws, category, notes):
    ws.sheet_view.showGridLines = False
    ws.page_setup.orientation = "portrait"
    ws.page_setup.fitToWidth = 1
    ws.page_setup.fitToHeight = 1
    ws.sheet_properties.pageSetUpPr.fitToPage = True
    ws.column_dimensions["A"].width = 25
    ws.column_dimensions["B"].width = 100
    merge_title(ws, 1, f"NEXTR {category} 주문서 작성 안내", 2)
    lines = [
        "노란색 셀은 구매자가 작성하는 입력칸입니다. 회색 셀은 참고 또는 해당 옵션이 제한된 칸입니다.",
        "색상 선택 시 색상코드를 반드시 입력하세요. 예: #0F0022 (영문 F처럼 6자리 HEX 코드)",
        "사이즈표에 없는 사이즈는 평소 입는 사이즈와 키(cm), 몸무게(kg)를 입력하세요.",
        "희망 납기일은 입력하지 않습니다. 디자인 확정 후 제작 기간은 약 2~3주입니다.",
        "주문서를 작성한 뒤 파일명을 팀명_카테고리_주문서.xlsx 형식으로 저장하세요.",
        "저장한 주문서와 로고·디자인 파일을 카카오채널 채팅창에 함께 첨부해 주세요.",
    ] + notes
    for r, text in enumerate(lines, 3):
        set_cell(ws, f"A{r}", f"{r-2}.", fill=SKY, bold=True, align="center")
        set_cell(ws, f"B{r}", text, fill=WHITE)
        ws.row_dimensions[r].height = 28 if len(text) > 55 else 22
    ws.freeze_panes = "A3"


def add_color_field(ws, row, label="색상"):
    set_cell(ws, f"A{row}", label, fill=GRAY, bold=True)
    set_cell(ws, f"B{row}", "", fill=YELLOW)
    set_cell(ws, f"C{row}", "색상코드 필수: #0F0022 형식", fill=SKY)
    return row + 1


def finish(ws):
    for row in range(1, ws.max_row + 1):
        ws.row_dimensions[row].height = max(ws.row_dimensions[row].height or 15, 20)
    for row in ws.iter_rows():
        for cell in row:
            if cell.value is not None and cell.border == Border():
                cell.border = BORDER
            fill_rgb = cell.fill.fgColor.rgb or ""
            if fill_rgb.endswith(YELLOW):
                cell.protection = Protection(locked=False, hidden=False)
    ws.protection.sheet = True
    ws.protection.selectLockedCells = False
    ws.protection.selectUnlockedCells = True
    ws.protection.formatCells = False
    ws.protection.formatColumns = False
    ws.protection.formatRows = False
    ws.protection.insertColumns = False
    ws.protection.insertRows = False
    ws.protection.deleteColumns = False
    ws.protection.deleteRows = False


def build_singlet(path, quantity_label, allow_names):
    wb = Workbook()
    ws = wb.active
    ws.title = "주문서"
    setup_ws(ws, f"NEXTR 싱글렛 주문서 ({quantity_label})", f"{quantity_label} · {'개인 이름·번호 입력 가능' if allow_names else '개인 이름·번호 입력 불가'} · 디자인 확정 후 제작 기간 약 2~3주")
    row, quantity_cell = add_basic(ws)
    row = add_color_field(ws, row + 1)
    row, size_total_cell = add_common_size_section(ws, row, allow_names)
    ws[quantity_cell] = f"={size_total_cell}"
    row = add_payment_summary(ws, row, quantity_cell)
    add_guide(wb.create_sheet("작성안내"), "싱글렛", [
        f"{quantity_label}: {'등판 개인 이름·번호 마킹이 가능합니다.' if allow_names else '개인 이름·번호 마킹은 불가하며 팀 로고·팀명만 상담 가능합니다.'}",
        "로고·디자인 파일은 PDF, AI, SVG, PNG 등을 카카오채널로 보내 주세요.",
    ])
    finish(ws)
    wb.save(path)


def add_tights_options(ws, row):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=8)
    set_cell(ws, f"A{row}", "타이즈 추가 선택 항목", fill=NAVY, bold=True, color=WHITE)
    fields = [
        ("정면 팀 로고", ["선택", "추가"]), ("후면 팀 로고", ["선택", "추가"]),
        ("허리밴드 팀 로고·무늬", ["선택", "추가"]), ("주머니", ["선택", "추가"]),
        ("길이", LENGTHS), ("색상", None),
    ]
    for i, (label, options) in enumerate(fields):
        r = row + 1 + i // 2
        col = 1 if i % 2 == 0 else 4
        set_cell(ws, f"{get_column_letter(col)}{r}", label, fill=GRAY, bold=True)
        set_cell(ws, f"{get_column_letter(col+1)}{r}", "", fill=YELLOW)
        if options:
            add_dropdown(ws, f"{get_column_letter(col+1)}{r}", options, label)
        else:
            set_cell(ws, f"{get_column_letter(col+2)}{r}", "색상코드 필수: #0F0022", fill=SKY)
    return row + 5


def build_tights(path):
    wb = Workbook()
    ws = wb.active
    ws.title = "주문서"
    setup_ws(ws, "NEXTR 타이즈 주문서", "정면·후면 팀 로고, 허리밴드 무늬, 색상, 주머니, 길이를 선택해 작성하세요 · 제작 기간 약 2~3주")
    row, quantity_cell = add_basic(ws)
    row = add_tights_options(ws, row + 1)
    row, size_total_cell = add_common_size_section(ws, row + 1, False, "타이즈 사이즈별 주문 수량")
    ws[quantity_cell] = f"={size_total_cell}"
    row = add_payment_summary(ws, row, quantity_cell)
    add_guide(wb.create_sheet("작성안내"), "타이즈", [
        "정면·후면 팀 로고 추가가 가능합니다.",
        "허리밴드에 팀 로고 또는 원하는 무늬 추가가 가능합니다.",
        "색상은 선택 가능하며 색상코드 입력이 필수입니다. 주머니와 길이(숏사각·2.5부·3부·5부·9부)를 선택하세요.",
        "로고·원하는 무늬·디자인 파일을 주문서와 함께 카카오채널로 보내 주세요.",
    ])
    finish(ws)
    wb.save(path)


def build_set(path, quantity_label, allow_names):
    wb = Workbook()
    ws = wb.active
    ws.title = "주문서"
    setup_ws(ws, f"NEXTR 싱글렛 세트 주문서 ({quantity_label})", f"싱글렛 + 타이즈 구성 · {quantity_label} · 제작 기간 약 2~3주")
    row, quantity_cell = add_basic(ws)
    row = add_color_field(ws, row + 1, "싱글렛 색상")
    row = add_tights_options(ws, row + 1)
    row, size_total_cell = add_common_size_section(ws, row + 1, allow_names, "싱글렛 세트 사이즈별 주문 수량")
    ws[quantity_cell] = f"={size_total_cell}"
    row = add_payment_summary(ws, row, quantity_cell)
    add_guide(wb.create_sheet("작성안내"), "싱글렛 세트", [
        f"싱글렛은 {quantity_label} 기준으로 {'개인 이름·번호 입력이 가능합니다.' if allow_names else '개인 이름·번호 입력이 불가합니다.'}",
        "타이즈는 정면·후면 팀 로고, 허리밴드 팀 로고·무늬, 색상, 주머니, 길이를 선택할 수 있습니다.",
        "싱글렛과 타이즈 각각의 색상코드를 반드시 입력하세요. 예: #0F0022",
        "로고·디자인 파일을 주문서와 함께 카카오채널로 보내 주세요.",
    ])
    finish(ws)
    wb.save(path)


def build_outer(path, quantity_label, allow_back_team_name):
    wb = Workbook()
    ws = wb.active
    ws.title = "주문서"
    setup_ws(ws, f"NEXTR 아우터 주문서 ({quantity_label})", f"{quantity_label} · 실리콘 전사 가능 규격 가로 10cm × 세로 5cm · 제작 기간 약 2~3주")
    row, quantity_cell = add_basic(ws)
    row = add_color_field(ws, row + 1, "아우터 색상")
    fields = [("정면 로고", ["선택", "추가"]), ("소매 로고", ["선택", "추가"]), ("실리콘 전사", ["선택", "가로 10cm × 세로 5cm"]), ("후면 팀명", ["선택", "추가"] if allow_back_team_name else ["선택", "불가"])]
    for i, (label, options) in enumerate(fields):
        r = row + i // 2
        col = 1 if i % 2 == 0 else 4
        set_cell(ws, f"{get_column_letter(col)}{r}", label, fill=GRAY, bold=True)
        set_cell(ws, f"{get_column_letter(col+1)}{r}", "", fill=YELLOW if options[-1] != "불가" else GRAY)
        add_dropdown(ws, f"{get_column_letter(col+1)}{r}", options, label)
    row += 3
    row, size_total_cell = add_common_size_section(ws, row + 1, False, "아우터 사이즈별 주문 수량")
    ws[quantity_cell] = f"={size_total_cell}"
    row = add_payment_summary(ws, row, quantity_cell)
    add_guide(wb.create_sheet("작성안내"), "아우터", [
        "5장 이상: 정면·소매 로고 적용 가능",
        "10장 이상: 5장 이상 옵션과 동일하며 후면 팀명 적용 가능",
        "실리콘 전사 규격은 가로 10cm × 세로 5cm입니다.",
        "로고·디자인 파일을 주문서와 함께 카카오채널로 보내 주세요.",
    ])
    finish(ws)
    wb.save(path)


build_singlet(OUT / "nextr_singlet_5_plus.xlsx", "5장 이상", False)
build_singlet(OUT / "nextr_singlet_10_plus.xlsx", "10장 이상", True)
build_tights(OUT / "nextr_tights_order_form.xlsx")
build_set(OUT / "nextr_singlet_set_5_plus.xlsx", "5장 이상", False)
build_set(OUT / "nextr_singlet_set_10_plus.xlsx", "10장 이상", True)
build_outer(OUT / "nextr_outer_5_plus.xlsx", "5장 이상", False)
build_outer(OUT / "nextr_outer_10_plus.xlsx", "10장 이상", True)
print("generated", len(list(OUT.glob("nextr_*.xlsx"))), "workbooks in", OUT)
