import { StatusBar } from 'expo-status-bar';
import {
  ScrollView,
  StyleSheet,
  Text,
  TouchableOpacity,
  View,
} from 'react-native';

import { useLanguage } from '../context/LanguageContext';
import type { Language, TranslationKey } from '../i18n/translations';

type LanguageOption = {
  value: Language;
  labelKey: TranslationKey;
};

const LANGUAGE_OPTIONS: LanguageOption[] = [
  { value: 'my', labelKey: 'myanmar' },
  { value: 'en', labelKey: 'english' },
];

type SettingsScreenProps = {
  onBack: () => void;
};

export default function SettingsScreen({ onBack }: SettingsScreenProps) {
  const { language, setLanguage, t } = useLanguage();

  const currentLanguageLabel = t(
    language === 'my' ? 'myanmar' : 'english'
  );

  return (
    <View style={styles.container}>
      <StatusBar style="dark" />

      <ScrollView
        showsVerticalScrollIndicator={false}
        contentContainerStyle={styles.scrollContent}
      >
        <View style={styles.header}>
          <TouchableOpacity
            style={styles.backButton}
            onPress={onBack}
            activeOpacity={0.7}
            accessibilityRole="button"
            accessibilityLabel={t('backToDashboard')}
          >
            <Text style={styles.backIcon}>←</Text>
          </TouchableOpacity>

          <View style={styles.headerText}>
            <Text style={styles.title}>{t('settings')}</Text>
            <Text style={styles.subtitle}>{t('settingsSubtitle')}</Text>
          </View>
        </View>

        <View style={styles.card}>
          <Text style={styles.cardTitle}>{t('language')}</Text>
          <Text style={styles.cardDescription}>
            {t('languageDescription')}
          </Text>

          <View style={styles.currentRow}>
            <Text style={styles.currentLabel}>
              {t('currentLanguage')}
            </Text>
            <Text style={styles.currentValue}>
              {currentLanguageLabel}
            </Text>
          </View>

          <View style={styles.options}>
            {LANGUAGE_OPTIONS.map((option) => {
              const isSelected = option.value === language;

              return (
                <TouchableOpacity
                  key={option.value}
                  style={[
                    styles.option,
                    isSelected && styles.optionSelected,
                  ]}
                  activeOpacity={0.75}
                  onPress={() => setLanguage(option.value)}
                  accessibilityRole="button"
                  accessibilityState={{ selected: isSelected }}
                  accessibilityLabel={t(option.labelKey)}
                >
                  <Text
                    style={[
                      styles.optionLabel,
                      isSelected && styles.optionLabelSelected,
                    ]}
                  >
                    {t(option.labelKey)}
                  </Text>

                  <View
                    style={[
                      styles.radio,
                      isSelected && styles.radioSelected,
                    ]}
                  >
                    {isSelected && (
                      <Text style={styles.checkIcon}>✓</Text>
                    )}
                  </View>
                </TouchableOpacity>
              );
            })}
          </View>
        </View>

        <Text style={styles.note}>{t('languageNote')}</Text>
      </ScrollView>
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#F7F8F4',
  },
  scrollContent: {
    padding: 20,
    paddingTop: 55,
    paddingBottom: 35,
  },
  header: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 14,
    marginBottom: 26,
  },
  backButton: {
    width: 46,
    height: 46,
    borderRadius: 23,
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#EEF0EB',
    alignItems: 'center',
    justifyContent: 'center',
  },
  backIcon: {
    fontSize: 22,
    fontWeight: '700',
    color: '#23835F',
  },
  headerText: {
    flex: 1,
  },
  title: {
    fontSize: 24,
    fontWeight: '800',
    color: '#202B27',
  },
  subtitle: {
    fontSize: 12,
    color: '#818A84',
    marginTop: 4,
  },
  card: {
    backgroundColor: '#FFFFFF',
    borderRadius: 20,
    padding: 18,
    borderWidth: 1,
    borderColor: '#EEF0EB',
  },
  cardTitle: {
    fontSize: 17,
    fontWeight: '800',
    color: '#26342D',
  },
  cardDescription: {
    fontSize: 12,
    color: '#818A84',
    lineHeight: 19,
    marginTop: 6,
  },
  currentRow: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: 12,
    backgroundColor: '#F1F7F2',
    borderRadius: 12,
    paddingHorizontal: 14,
    paddingVertical: 12,
    marginTop: 18,
    marginBottom: 14,
  },
  currentLabel: {
    fontSize: 12,
    color: '#68736C',
  },
  currentValue: {
    fontSize: 12,
    fontWeight: '800',
    color: '#23835F',
  },
  options: {
    gap: 10,
  },
  option: {
    minHeight: 60,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: 12,
    borderRadius: 14,
    borderWidth: 1,
    borderColor: '#EEF0EB',
    paddingHorizontal: 16,
    paddingVertical: 12,
  },
  optionSelected: {
    backgroundColor: '#F1F7F2',
    borderColor: '#BFDCCB',
  },
  optionLabel: {
    flex: 1,
    fontSize: 15,
    fontWeight: '700',
    color: '#26342D',
  },
  optionLabelSelected: {
    color: '#23835F',
  },
  radio: {
    width: 24,
    height: 24,
    borderRadius: 12,
    borderWidth: 1.5,
    borderColor: '#C9D2CB',
    alignItems: 'center',
    justifyContent: 'center',
  },
  radioSelected: {
    backgroundColor: '#23835F',
    borderColor: '#23835F',
  },
  checkIcon: {
    fontSize: 13,
    fontWeight: '800',
    color: '#FFFFFF',
  },
  note: {
    textAlign: 'center',
    fontSize: 11,
    color: '#929B94',
    lineHeight: 17,
    marginTop: 20,
  },
});
