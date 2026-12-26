import '../core/formatters.dart';

class Party {
  final String id;
  final String name;
  final String? alias;
  final String groupType; // 'debtor' | 'creditor' | 'both'
  final String? address;
  final String? city;
  final String stateName;
  final String stateCode;
  final String? gstin;
  final String? pan;
  final String? phone;
  final String? bankName;
  final String? bankAccountNo;
  final String? bankIfsc;
  final String? bankBranch;

  const Party({
    required this.id,
    required this.name,
    this.alias,
    required this.groupType,
    this.address,
    this.city,
    required this.stateName,
    required this.stateCode,
    this.gstin,
    this.pan,
    this.phone,
    this.bankName,
    this.bankAccountNo,
    this.bankIfsc,
    this.bankBranch,
  });

  String get groupLabel => switch (groupType) {
    'creditor' => 'Sundry Creditors',
    'both' => 'Debtor & Creditor',
    _ => 'Sundry Debtors',
  };

  String get groupShort => switch (groupType) {
    'creditor' => 'Creditor',
    'both' => 'Both',
    _ => 'Debtor',
  };

  String get placeOfSupply => '$stateCode-$stateName';

  bool get hasBankDetails =>
      (bankName != null && bankName!.trim().isNotEmpty) ||
      (bankAccountNo != null && bankAccountNo!.trim().isNotEmpty);

  factory Party.fromJson(Map<String, dynamic> json) => Party(
    id: json['id'] as String,
    name: json['name'] as String,
    alias: json['alias'] as String?,
    groupType: (json['group_type'] as String?) ?? 'debtor',
    address: json['address'] as String?,
    city: json['city'] as String?,
    stateName: (json['state_name'] as String?) ?? 'Gujarat',
    stateCode: (json['state_code'] as String?) ?? '24',
    gstin: json['gstin'] as String?,
    pan: json['pan'] as String?,
    phone: json['phone'] as String?,
    bankName: json['bank_name'] as String?,
    bankAccountNo: json['bank_account_no'] as String?,
    bankIfsc: json['bank_ifsc'] as String?,
    bankBranch: json['bank_branch'] as String?,
  );

  Map<String, dynamic> toPayload() => {
    'name': name.trim(),
    'alias': alias,
    'group_type': groupType,
    'address': address,
    'city': city,
    'state_name': stateName,
    'state_code': stateCode,
    'gstin': gstin,
    'pan': pan,
    'phone': phone,
    'bank_name': bankName,
    'bank_account_no': bankAccountNo,
    'bank_ifsc': bankIfsc,
    'bank_branch': bankBranch,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  };
}

class OpeningBalance {
  final String id;
  final String companyId;
  final String fyId;
  final String partyId;
  final double amount;
  final String dcType; // 'DB' | 'CR'

  const OpeningBalance({
    required this.id,
    required this.companyId,
    required this.fyId,
    required this.partyId,
    required this.amount,
    required this.dcType,
  });

  double get signedAmount => dcType == 'CR' ? -amount : amount;

  factory OpeningBalance.fromJson(Map<String, dynamic> json) => OpeningBalance(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    fyId: json['fy_id'] as String,
    partyId: json['party_id'] as String,
    amount: AppFormat.parseNum(json['amount']),
    dcType: (json['dc_type'] as String?) ?? 'DB',
  );
}
