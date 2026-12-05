<script setup>
import { reactive, ref, computed, watch, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore, useMapGetter } from 'dashboard/composables/store';

import WithLabel from 'v3/components/Form/WithLabel.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import SelectInput from 'dashboard/components-next/select/Select.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
const store = useStore();
const teams = useMapGetter('teams/getTeams');
const labels = useMapGetter('labels/getLabels');
// Literal tokens the backend replaces; passed as params because vue-i18n reads {{ }} as interpolation.
const placeholders = { protocol: '{{protocolo}}', sector: '{{setor}}' };

const isUpdating = ref(false);
const state = reactive({
  enabled: false,
  menuMessage: '',
  invalidMessage: '',
  confirmationMessage: '',
  options: [],
});

const teamOptions = computed(() => [
  { label: t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.NO_TEAM'), value: '' },
  ...teams.value.map(team => ({ label: team.name, value: team.id })),
]);

const labelOptions = computed(() => [
  { label: t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.NO_LABEL'), value: '' },
  ...labels.value.map(label => ({ label: label.title, value: label.title })),
]);

const WEEK_DAYS = [0, 1, 2, 3, 4, 5, 6];
const dayLabels = computed(() => [
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.0'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.1'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.2'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.3'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.4'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.5'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.6'),
]);

// An empty `days` list means the sector works every day.
const emptyOption = () => ({
  label: '',
  team_id: '',
  conversation_label: '',
  days: [],
  start_time: '',
  end_time: '',
});

const isDayOn = (option, day) =>
  !option.days.length || option.days.includes(day);

const toggleDay = (option, day) => {
  const days = option.days.length ? option.days : [...WEEK_DAYS];
  option.days = days.includes(day)
    ? days.filter(d => d !== day)
    : [...days, day].sort();
};

const loadConfig = () => {
  const config = props.inbox.menu_triage_config || {};
  state.enabled = config.enabled === true;
  state.menuMessage = config.menu_message || '';
  state.invalidMessage = config.invalid_message || '';
  state.confirmationMessage = config.confirmation_message || '';
  state.options = (config.options || []).map(option => ({
    ...emptyOption(),
    ...option,
    team_id: option.team_id || '',
    conversation_label: option.conversation_label || '',
    days: option.days || [],
  }));
  if (!state.options.length) state.options = [emptyOption()];
};

onMounted(() => {
  store.dispatch('teams/get');
  store.dispatch('labels/get');
  loadConfig();
});
watch(() => props.inbox.id, loadConfig);

// Rows left completely blank are dropped; a row with a team or label needs a sector name.
const filledOptions = computed(() =>
  state.options.filter(option => option.label.trim())
);
const hasUnnamedOptions = computed(() =>
  state.options.some(
    option =>
      !option.label.trim() && (option.team_id || option.conversation_label)
  )
);

const addOption = () => state.options.push(emptyOption());
const removeOption = index => state.options.splice(index, 1);

const save = async () => {
  if (hasUnnamedOptions.value) {
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.NAME_REQUIRED'));
    return;
  }
  if (state.enabled && !filledOptions.value.length) {
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.NO_OPTIONS'));
    return;
  }

  isUpdating.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      menu_triage_config: {
        enabled: state.enabled,
        menu_message: state.menuMessage,
        invalid_message: state.invalidMessage,
        confirmation_message: state.confirmationMessage,
        options: filledOptions.value.map(option => ({
          label: option.label.trim(),
          team_id: option.team_id ? Number(option.team_id) : null,
          conversation_label: option.conversation_label,
          days: option.days.length === WEEK_DAYS.length ? [] : option.days,
          start_time: option.start_time,
          end_time: option.end_time,
        })),
      },
    });
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.SAVE_SUCCESS'));
  } catch {
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.SAVE_ERROR'));
  } finally {
    isUpdating.value = false;
  }
};
</script>

<template>
  <div class="mx-6 max-w-4xl">
    <SettingsToggleSection
      v-model="state.enabled"
      :header="$t('INBOX_MGMT.MENU_TRIAGE.TITLE')"
      :description="$t('INBOX_MGMT.MENU_TRIAGE.SUBTITLE')"
    >
      <template v-if="state.enabled" #editor>
        <div class="grid gap-5">
          <WithLabel
            :label="$t('INBOX_MGMT.MENU_TRIAGE.MENU_MESSAGE.LABEL')"
            :help-message="$t('INBOX_MGMT.MENU_TRIAGE.MENU_MESSAGE.HELP')"
            name="menu_message"
          >
            <TextArea
              v-model="state.menuMessage"
              :placeholder="
                $t('INBOX_MGMT.MENU_TRIAGE.MENU_MESSAGE.PLACEHOLDER')
              "
              :max-length="1000"
              auto-height
              class="w-full"
            />
          </WithLabel>

          <div class="flex flex-col gap-3">
            <span class="text-sm font-medium text-n-slate-12">
              {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.LABEL') }}
            </span>
            <p class="text-xs text-n-slate-11">
              {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.HELP') }}
            </p>
            <div
              v-for="(option, index) in state.options"
              :key="index"
              class="flex flex-wrap items-end gap-3 p-3 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak"
            >
              <span class="text-heading-3 text-n-slate-12 pb-2 w-6">
                {{ index + 1 }}
              </span>
              <Input
                v-model="option.label"
                class="flex-1 min-w-48"
                :label="$t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.SECTOR')"
                :placeholder="
                  $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.SECTOR_PLACEHOLDER')
                "
              />
              <div class="flex flex-col gap-1">
                <span class="text-sm text-n-slate-12">
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.TEAM') }}
                </span>
                <SelectInput v-model="option.team_id" :options="teamOptions" />
              </div>
              <div class="flex flex-col gap-1">
                <span class="text-sm text-n-slate-12">
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.CONVERSATION_LABEL') }}
                </span>
                <SelectInput
                  v-model="option.conversation_label"
                  :options="labelOptions"
                />
              </div>
              <Input
                v-model="option.start_time"
                type="time"
                :label="$t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.START_TIME')"
              />
              <Input
                v-model="option.end_time"
                type="time"
                :label="$t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.END_TIME')"
              />
              <div class="flex flex-col gap-1">
                <span class="text-sm text-n-slate-12">
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAYS') }}
                </span>
                <div class="flex gap-1">
                  <button
                    v-for="day in WEEK_DAYS"
                    :key="day"
                    type="button"
                    class="size-8 rounded-lg text-xs font-medium outline outline-1 -outline-offset-1"
                    :class="
                      isDayOn(option, day)
                        ? 'bg-n-blue-9 text-white outline-n-blue-9'
                        : 'bg-n-surface-1 text-n-slate-11 outline-n-weak'
                    "
                    @click="toggleDay(option, day)"
                  >
                    {{ dayLabels[day] }}
                  </button>
                </div>
              </div>
              <NextButton
                icon="i-lucide-trash-2"
                ruby
                ghost
                sm
                :disabled="state.options.length === 1"
                @click="removeOption(index)"
              />
            </div>
            <div>
              <NextButton
                icon="i-lucide-plus"
                sm
                slate
                faded
                :label="$t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.ADD')"
                @click="addOption"
              />
            </div>
          </div>

          <WithLabel
            :label="$t('INBOX_MGMT.MENU_TRIAGE.INVALID_MESSAGE.LABEL')"
            :help-message="$t('INBOX_MGMT.MENU_TRIAGE.INVALID_MESSAGE.HELP')"
            name="invalid_message"
          >
            <TextArea
              v-model="state.invalidMessage"
              :placeholder="
                $t('INBOX_MGMT.MENU_TRIAGE.INVALID_MESSAGE.PLACEHOLDER')
              "
              :max-length="500"
              auto-height
              class="w-full"
            />
          </WithLabel>

          <WithLabel
            :label="$t('INBOX_MGMT.MENU_TRIAGE.CONFIRMATION_MESSAGE.LABEL')"
            :help-message="
              $t(
                'INBOX_MGMT.MENU_TRIAGE.CONFIRMATION_MESSAGE.HELP',
                placeholders
              )
            "
            name="confirmation_message"
          >
            <TextArea
              v-model="state.confirmationMessage"
              :placeholder="
                $t(
                  'INBOX_MGMT.MENU_TRIAGE.CONFIRMATION_MESSAGE.PLACEHOLDER',
                  placeholders
                )
              "
              :max-length="500"
              auto-height
              class="w-full"
            />
          </WithLabel>
        </div>
      </template>
    </SettingsToggleSection>

    <div class="mt-6">
      <NextButton
        :label="$t('INBOX_MGMT.MENU_TRIAGE.SAVE')"
        :is-loading="isUpdating"
        @click="save"
      />
    </div>
  </div>
</template>
