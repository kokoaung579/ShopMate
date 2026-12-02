import { useEffect, useState } from 'react';
import { StatusBar } from 'expo-status-bar';
import {
  ActivityIndicator,
  BackHandler,
  ScrollView,
  StyleSheet,
  Text,
  TouchableOpacity,
  View,
} from 'react-native';

import { LanguageProvider, useLanguage } from './src/context/LanguageContext';
import SettingsScreen from './src/screens/SettingsScreen';

const StatCard = ({
  title,
  value,
  subtitle,
  color,
}: {
  title: string;
  value: string;
  subtitle: string;
  color: string;
}) => (
  <View style={styles.statCard}>
    <View style={[styles.statDot, { backgroundColor: color }]} />
    <Text style={styles.statTitle}>{title}</Text>
    <Text style={styles.statValue}>{value}</Text>
    <Text style={styles.statSubtitle}>{subtitle}</Text>
  </View>
);

const QuickAction = ({
  icon,
  title,
  subtitle,
}: {
  icon: string;
  title: string;
  subtitle: string;
}) => (
  <TouchableOpacity style={styles.actionCard} activeOpacity={0.75}>
    <Text style={styles.actionIcon}>{icon}</Text>
    <Text style={styles.actionTitle}>{title}</Text>
    <Text style={styles.actionSubtitle}>{subtitle}</Text>
  </TouchableOpacity>
);

type Screen = 'dashboard' | 'settings';

function DashboardScreen({
  onOpenSettings,
}: {
  onOpenSettings: () => void;
}) {
  const { t } = useLanguage();

  return (
    <View style={styles.container}>
      <StatusBar style="dark" />

      <ScrollView
        showsVerticalScrollIndicator={false}
        contentContainerStyle={styles.scrollContent}
      >
        {/* Header */}
        <View style={styles.header}>
          <View style={styles.headerText}>
            <Text style={styles.brand}>{t('appName')}</Text>
            <Text style={styles.greeting}>{t('greeting')} 👋</Text>
            <Text style={styles.welcome}>{t('welcome')}</Text>
          </View>

          <View style={styles.headerActions}>
            <TouchableOpacity
              style={styles.settingsButton}
              onPress={onOpenSettings}
              activeOpacity={0.7}
              accessibilityRole="button"
              accessibilityLabel={t('settings')}
            >
              <Text style={styles.settingsIcon}>⚙️</Text>
            </TouchableOpacity>

            <TouchableOpacity style={styles.profileButton}>
              <Text style={styles.profileText}>S</Text>
            </TouchableOpacity>
          </View>
        </View>

        {/* Sales Summary */}
        <View style={styles.salesCard}>
          <Text style={styles.salesLabel}>{t('todaySales')}</Text>
          <Text style={styles.salesValue}>125,000 Ks</Text>
          <Text style={styles.salesNote}>{t('salesNote')}</Text>

          <View style={styles.salesFooter}>
            <Text style={styles.salesFooterText}>
              📈 {t('transactionsToday', { count: 12 })}
            </Text>
            <Text style={styles.salesFooterText}>
              {t('viewDetails')} →
            </Text>
          </View>
        </View>

        {/* Overview */}
        <View style={styles.sectionHeader}>
          <Text style={styles.sectionTitle}>{t('shopOverview')}</Text>
          <Text style={styles.sectionSubtitle}>
            {t('shopOverviewHint')}
          </Text>
        </View>

        <View style={styles.statsGrid}>
          <StatCard
            title={t('products')}
            value="248"
            subtitle={t('productsSubtitle')}
            color="#4285D4"
          />
          <StatCard
            title={t('lowStock')}
            value="08"
            subtitle={t('lowStockSubtitle')}
            color="#E69B36"
          />
          <StatCard
            title={t('orders')}
            value="12"
            subtitle={t('ordersSubtitle')}
            color="#299D72"
          />
          <StatCard
            title={t('customers')}
            value="86"
            subtitle={t('customersSubtitle')}
            color="#9874D4"
          />
        </View>

        {/* Quick Actions */}
        <View style={styles.sectionHeader}>
          <Text style={styles.sectionTitle}>{t('quickActions')}</Text>
          <Text style={styles.sectionSubtitle}>
            {t('quickActionsHint')}
          </Text>
        </View>

        <View style={styles.actionsGrid}>
          <QuickAction
            icon="🛒"
            title={t('newSale')}
            subtitle={t('newSaleHint')}
          />
          <QuickAction
            icon="📦"
            title={t('addProduct')}
            subtitle={t('addProductHint')}
          />
          <QuickAction
            icon="📥"
            title={t('stockIn')}
            subtitle={t('stockInHint')}
          />
          <QuickAction
            icon="📊"
            title={t('reports')}
            subtitle={t('reportsHint')}
          />
        </View>

        {/* Recent Activity */}
        <View style={styles.sectionHeader}>
          <Text style={styles.sectionTitle}>{t('recentActivity')}</Text>
          <Text style={styles.sectionSubtitle}>
            {t('recentActivityHint')}
          </Text>
        </View>

        <View style={styles.activityCard}>
          <View style={styles.activityRow}>
            <View style={styles.activityIcon}>
              <Text>🛍️</Text>
            </View>
            <View style={styles.activityInfo}>
              <Text style={styles.activityTitle}>
                {t('activityNewSale')}
              </Text>
              <Text style={styles.activityTime}>
                {t('todayAt', { time: '09:15 AM' })}
              </Text>
            </View>
            <Text style={styles.activityAmount}>+25,000 Ks</Text>
          </View>

          <View style={styles.activityDivider} />

          <View style={styles.activityRow}>
            <View style={styles.activityIcon}>
              <Text>📦</Text>
            </View>
            <View style={styles.activityInfo}>
              <Text style={styles.activityTitle}>
                {t('activityStockUpdated')}
              </Text>
              <Text style={styles.activityTime}>
                {t('todayAt', { time: '08:45 AM' })}
              </Text>
            </View>
            <Text style={styles.activityStatus}>{t('completed')}</Text>
          </View>
        </View>

        <Text style={styles.footer}>{t('footer')}</Text>
      </ScrollView>
    </View>
  );
}

function AppShell() {
  const { isLoading } = useLanguage();
  const [screen, setScreen] = useState<Screen>('dashboard');

  useEffect(() => {
    if (screen !== 'settings') {
      return;
    }

    const subscription = BackHandler.addEventListener(
      'hardwareBackPress',
      () => {
        setScreen('dashboard');
        return true;
      }
    );

    return () => subscription.remove();
  }, [screen]);

  // Wait for the saved language before showing labels, so the dashboard never
  // flashes in Myanmar when the shop owner has chosen English.
  if (isLoading) {
    return (
      <View style={styles.container}>
        <StatusBar style="dark" />
        <View style={styles.loadingContent}>
          <Text style={styles.loadingBrand}>ShopMate</Text>
          <ActivityIndicator color="#23835F" />
        </View>
      </View>
    );
  }

  if (screen === 'settings') {
    return <SettingsScreen onBack={() => setScreen('dashboard')} />;
  }

  return <DashboardScreen onOpenSettings={() => setScreen('settings')} />;
}

export default function App() {
  return (
    <LanguageProvider>
      <AppShell />
    </LanguageProvider>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#F7F8F4',
  },
  loadingContent: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    gap: 14,
  },
  loadingBrand: {
    fontSize: 18,
    fontWeight: '800',
    color: '#23835F',
  },
  scrollContent: {
    padding: 20,
    paddingTop: 55,
    paddingBottom: 35,
  },
  header: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    marginBottom: 25,
  },
  headerText: {
    flex: 1,
    paddingRight: 12,
  },
  headerActions: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 10,
  },
  brand: {
    fontSize: 17,
    fontWeight: '800',
    color: '#23835F',
    marginBottom: 12,
  },
  greeting: {
    fontSize: 25,
    fontWeight: '800',
    color: '#202B27',
  },
  welcome: {
    fontSize: 13,
    color: '#818A84',
    marginTop: 5,
  },
  settingsButton: {
    width: 46,
    height: 46,
    borderRadius: 23,
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#EEF0EB',
    alignItems: 'center',
    justifyContent: 'center',
  },
  settingsIcon: {
    fontSize: 19,
  },
  profileButton: {
    width: 46,
    height: 46,
    borderRadius: 23,
    backgroundColor: '#DDEFE5',
    alignItems: 'center',
    justifyContent: 'center',
  },
  profileText: {
    fontSize: 20,
    fontWeight: '800',
    color: '#23835F',
  },
  salesCard: {
    backgroundColor: '#237D5B',
    borderRadius: 22,
    padding: 22,
    marginBottom: 28,
  },
  salesLabel: {
    fontSize: 14,
    color: '#D8F0E3',
  },
  salesValue: {
    fontSize: 32,
    fontWeight: '800',
    color: '#FFFFFF',
    marginTop: 10,
  },
  salesNote: {
    fontSize: 12,
    color: '#D8F0E3',
    marginTop: 5,
  },
  salesFooter: {
    borderTopWidth: 1,
    borderTopColor: '#57977C',
    marginTop: 20,
    paddingTop: 14,
    flexDirection: 'row',
    justifyContent: 'space-between',
    flexWrap: 'wrap',
    gap: 8,
  },
  salesFooterText: {
    fontSize: 11,
    color: '#FFFFFF',
  },
  sectionHeader: {
    marginBottom: 14,
    marginTop: 5,
  },
  sectionTitle: {
    fontSize: 18,
    fontWeight: '800',
    color: '#26342D',
  },
  sectionSubtitle: {
    fontSize: 12,
    color: '#8B958E',
    marginTop: 4,
  },
  statsGrid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: 12,
    marginBottom: 25,
  },
  statCard: {
    width: '48%',
    flexGrow: 1,
    backgroundColor: '#FFFFFF',
    borderRadius: 17,
    padding: 16,
    borderWidth: 1,
    borderColor: '#EEF0EB',
  },
  statDot: {
    width: 9,
    height: 9,
    borderRadius: 5,
    marginBottom: 12,
  },
  statTitle: {
    fontSize: 13,
    color: '#77827A',
  },
  statValue: {
    fontSize: 26,
    fontWeight: '800',
    color: '#26342D',
    marginTop: 5,
  },
  statSubtitle: {
    fontSize: 11,
    color: '#929B94',
    marginTop: 5,
  },
  actionsGrid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: 12,
    marginBottom: 25,
  },
  actionCard: {
    width: '48%',
    flexGrow: 1,
    backgroundColor: '#FFFFFF',
    borderRadius: 17,
    padding: 16,
    borderWidth: 1,
    borderColor: '#EEF0EB',
  },
  actionIcon: {
    fontSize: 25,
    marginBottom: 13,
  },
  actionTitle: {
    fontSize: 14,
    fontWeight: '800',
    color: '#26342D',
  },
  actionSubtitle: {
    fontSize: 11,
    color: '#8B958E',
    marginTop: 5,
  },
  activityCard: {
    backgroundColor: '#FFFFFF',
    borderRadius: 17,
    paddingHorizontal: 15,
    borderWidth: 1,
    borderColor: '#EEF0EB',
  },
  activityRow: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingVertical: 16,
    gap: 10,
  },
  activityIcon: {
    width: 38,
    height: 38,
    borderRadius: 12,
    backgroundColor: '#F0F5EF',
    alignItems: 'center',
    justifyContent: 'center',
  },
  activityInfo: {
    flex: 1,
  },
  activityTitle: {
    fontSize: 13,
    fontWeight: '700',
    color: '#26342D',
  },
  activityTime: {
    fontSize: 10,
    color: '#929B94',
    marginTop: 4,
  },
  activityAmount: {
    fontSize: 12,
    fontWeight: '700',
    color: '#23835F',
  },
  activityStatus: {
    fontSize: 10,
    color: '#23835F',
  },
  activityDivider: {
    height: 1,
    backgroundColor: '#F0F1ED',
  },
  footer: {
    textAlign: 'center',
    fontSize: 11,
    color: '#A0A9A2',
    marginTop: 25,
  },
});
