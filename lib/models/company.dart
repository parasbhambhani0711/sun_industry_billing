class Company {
  final String id;
  final String code;
  final String name;
  final String address;
  final String stateName;
  final String stateCode;
  final String gstin;
  final String invoicePrefix;
  final String bankName;
  final String bankAccountNo;
  final String bankIfsc;
  final String jurisdictionCity;
  final bool showCasesField;
  final List<String> terms;

  const Company({
    required this.id,
    required this.code,
    required this.name,
    required this.address,
    required this.stateName,
    required this.stateCode,
    required this.gstin,
    required this.invoicePrefix,
    required this.bankName,
    required this.bankAccountNo,
    required this.bankIfsc,
    required this.jurisdictionCity,
    required this.showCasesField,
    required this.terms,
  });

  factory Company.fromJson(Map<String, dynamic> json) => Company(
    id: json['id'] as String,
    code: json['code'] as String,
    name: json['name'] as String,
    address: json['address'] as String,
    stateName: json['state_name'] as String,
    stateCode: json['state_code'] as String,
    gstin: json['gstin'] as String,
    invoicePrefix: json['invoice_prefix'] as String,
    bankName: json['bank_name'] as String,
    bankAccountNo: json['bank_account_no'] as String,
    bankIfsc: json['bank_ifsc'] as String,
    jurisdictionCity: json['jurisdiction_city'] as String,
    showCasesField: (json['show_cases_field'] as bool?) ?? false,
    terms: List<String>.from((json['terms'] as List?) ?? const []),
  );
}

class FinancialYear {
  final String id;
  final String companyId;
  final String label;
  final String shortCode;
  final DateTime startDate;
  final DateTime endDate;
  final bool isTest;
  final bool isClosed;
  final int nextSalesSeq;

  const FinancialYear({
    required this.id,
    required this.companyId,
    required this.label,
    required this.shortCode,
    required this.startDate,
    required this.endDate,
    required this.isTest,
    required this.isClosed,
    required this.nextSalesSeq,
  });

  factory FinancialYear.fromJson(Map<String, dynamic> json) => FinancialYear(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    label: json['label'] as String,
    shortCode: json['short_code'] as String,
    startDate: DateTime.parse(json['start_date'] as String),
    endDate: DateTime.parse(json['end_date'] as String),
    isTest: (json['is_test'] as bool?) ?? false,
    isClosed: (json['is_closed'] as bool?) ?? false,
    nextSalesSeq: (json['next_sales_seq'] as num?)?.toInt() ?? 1,
  );
}
