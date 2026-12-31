String ledgerKindLabel(String value) =>
    const {
      'opening': 'ماندهٔ افتتاحیه',
      'income': 'واریز',
      'expense': 'برداشت',
      'transfer': 'انتقال',
      'exchange': 'تبدیل ارز',
      'charge': 'خرید و فروش',
      'cancelCharge': 'لغو خرید',
      'merchantRefund': 'بازپرداخت فروشگاه',
      'returnCredit': 'بازگشت اعتبار',
      'creditReturn': 'بازگشت اعتبار',
      'reversal': 'اصلاح ثبت',
      'allocate': 'تخصیص اعتبار'
    }[value] ??
    value;

String ledgerDisplayLabel(String kind, String label) {
  const systemLabels = {
    'opening': 'Opening position',
    'cancelCharge': 'Cancel charge',
    'merchantRefund': 'Merchant refund',
    'returnCredit': 'Return credit',
    'reversal': 'Reversal',
    'allocate': 'Allocate credit'
  };
  return label.isEmpty || label == systemLabels[kind]
      ? ledgerKindLabel(kind)
      : label;
}
