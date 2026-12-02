export type Language = 'my' | 'en';

const my = {
  appName: 'ShopMate',
  greeting: 'မင်္ဂလာပါ',
  welcome: 'သင့်ဆိုင်ရဲ့ နေ့စဉ်အခြေအနေ',

  todaySales: 'ယနေ့ ရောင်းအား',
  salesNote: 'ဒီနေ့ရဲ့ စုစုပေါင်း ရောင်းအား',
  transactionsToday: 'ဒီနေ့ အရောင်းအဝယ် {count} ကြိမ်',
  viewDetails: 'အသေးစိတ် ကြည့်ရန်',

  shopOverview: 'ဆိုင်အခြေအနေ',
  shopOverviewHint: 'ဒီနေ့အတွက် အနှစ်ချုပ်',
  products: 'ကုန်ပစ္စည်းများ',
  productsSubtitle: 'စုစုပေါင်း ပစ္စည်း',
  lowStock: 'လက်ကျန်နည်း',
  lowStockSubtitle: 'ပစ္စည်း လက်ကျန်နည်း',
  orders: 'အော်ဒါများ',
  ordersSubtitle: 'ဒီနေ့ အော်ဒါ',
  customers: 'ဖောက်သည်များ',
  customersSubtitle: 'စုစုပေါင်း ဖောက်သည်',

  quickActions: 'အမြန်လုပ်ဆောင်ရန်',
  quickActionsHint: 'မကြာခဏ သုံးတဲ့ လုပ်ဆောင်ချက်များ',
  newSale: 'အရောင်းအသစ်',
  newSaleHint: 'အရောင်း စတင်ရန်',
  addProduct: 'ပစ္စည်းထည့်ရန်',
  addProductHint: 'ကုန်ပစ္စည်းအသစ် ထည့်ရန်',
  stockIn: 'ပစ္စည်းအဝင်',
  stockInHint: 'လက်ကျန်ပစ္စည်း ဖြည့်ရန်',
  reports: 'အစီရင်ခံစာများ',
  reportsHint: 'အရောင်းအစီရင်ခံစာ ကြည့်ရန်',

  recentActivity: 'နောက်ဆုံးလုပ်ဆောင်ချက်များ',
  recentActivityHint: 'နောက်ဆုံး အရောင်းနှင့် ပစ္စည်း လုပ်ဆောင်ချက်များ',
  activityNewSale: 'အရောင်းအသစ်',
  activityStockUpdated: 'ပစ္စည်း လက်ကျန် ပြင်ဆင်ပြီး',
  todayAt: 'ယနေ့ {time}',
  completed: 'ပြီးစီး',

  footer: 'ShopMate · သင့်ဆိုင်ကို လွယ်ကူစွာ စီမံခန့်ခွဲပါ',

  settings: 'ဆက်တင်များ',
  settingsSubtitle: 'အသုံးပြုမှု ဆက်တင်များ',
  backToDashboard: 'ပင်မစာမျက်နှာသို့ ပြန်ရန်',
  language: 'ဘာသာစကား',
  languageDescription: 'သင့်အတွက် အဆင်ပြေဆုံး ဘာသာစကားကို ရွေးချယ်ပါ။',
  currentLanguage: 'လက်ရှိ ဘာသာစကား',
  languageNote: 'ရွေးချယ်မှုကို အလိုအလျောက် သိမ်းဆည်းထားပါသည်။',
  myanmar: 'မြန်မာ',
  english: 'English',
  profile: 'ပရိုဖိုင်',
} as const;

export type TranslationKey = keyof typeof my;

const en: Record<TranslationKey, string> = {
  appName: 'ShopMate',
  greeting: 'Hello',
  welcome: "Here's how your shop is doing today",

  todaySales: "Today's Sales",
  salesNote: "Today's total sales",
  transactionsToday: '{count} transactions today',
  viewDetails: 'View details',

  shopOverview: 'Shop Overview',
  shopOverviewHint: 'A quick look at your shop today',
  products: 'Products',
  productsSubtitle: 'Total products',
  lowStock: 'Low Stock',
  lowStockSubtitle: 'Running low',
  orders: 'Orders',
  ordersSubtitle: "Today's orders",
  customers: 'Customers',
  customersSubtitle: 'Total customers',

  quickActions: 'Quick Actions',
  quickActionsHint: 'The things you do most often',
  newSale: 'New Sale',
  newSaleHint: 'Start a sale',
  addProduct: 'Add Product',
  addProductHint: 'Add a new item',
  stockIn: 'Stock In',
  stockInHint: 'Restock your items',
  reports: 'Reports',
  reportsHint: 'View sales reports',

  recentActivity: 'Recent Activity',
  recentActivityHint: 'Latest sales and stock updates',
  activityNewSale: 'New Sale',
  activityStockUpdated: 'Stock Updated',
  todayAt: 'Today, {time}',
  completed: 'Completed',

  footer: 'ShopMate · Manage your shop with ease',

  settings: 'Settings',
  settingsSubtitle: 'App preferences',
  backToDashboard: 'Back to Dashboard',
  language: 'Language',
  languageDescription: 'Choose the language you are most comfortable with.',
  currentLanguage: 'Current language',
  languageNote: 'Your choice is saved automatically.',
  myanmar: 'Myanmar',
  english: 'English',
  profile: 'Profile',
};

export const translations: Record<Language, Record<TranslationKey, string>> = {
  my,
  en,
};

/**
 * Looks up a label in the selected language. If a key is ever missing at
 * runtime, it falls back to Myanmar and finally to the key itself instead of
 * rendering `undefined`.
 */
export function getTranslation(
  language: Language,
  key: TranslationKey
): string {
  return translations[language][key] || translations.my[key] || key;
}
