import '../../models/company.dart';

class CompanyBankProfile {
  final String addressLine1;
  final String addressLine2;
  final String bankName;
  final String accountNo;
  final String ifsc;
  final String jurisdiction;

  const CompanyBankProfile({
    required this.addressLine1,
    required this.addressLine2,
    required this.bankName,
    required this.accountNo,
    required this.ifsc,
    required this.jurisdiction,
  });

  static CompanyBankProfile forCompany(Company company) {
    final code = company.stateCode.trim();
    if (code == '27') {
      return const CompanyBankProfile(
        addressLine1: 'SIVAGAMINAGAR, OPP. ORLAM CHURCH,',
        addressLine2: 'PADMA THEATRE, MALAD WEST.',
        bankName: 'SOUTH INDIAN BANK',
        accountNo: '060073000000920',
        ifsc: 'SIBL0000360',
        jurisdiction: 'MUMBAI',
      );
    }
    return const CompanyBankProfile(
      addressLine1:
          'QT 78/DT 26Q 356, REFUGI COLONY, OPP GANGA JEWELERS, BACKSIDE,',
      addressLine2: 'RAJKOT.',
      bankName: 'HDFC BANK',
      accountNo: '50200028328311',
      ifsc: 'HDFC0001253',
      jurisdiction: 'RAJKOT',
    );
  }
}
