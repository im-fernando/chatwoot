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
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';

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

// Weekday numbers follow Ruby/JS (0 = Sunday); the list starts on Monday.
const WEEK_DAYS = [1, 2, 3, 4, 5, 6, 0];
const dayLabels = computed(() => [
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.0'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.1'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.2'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.3'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.4'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.5'),
  t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.DAY_NAMES.6'),
]);

// `schedule` is indexed by weekday. Without `hasSchedule` the sector works 24h every day;
// an open day with blank times works all day.
const buildSchedule = (saved = null) =>
  [0, 1, 2, 3, 4, 5, 6].map(day => ({
    open: !saved || Boolean(saved[day]),
    start: saved?.[day]?.start || '',
    end: saved?.[day]?.end || '',
  }));

const emptyOption = () => ({
  label: '',
  team_id: '',
  conversation_label: '',
  hasSchedule: false,
  schedule: buildSchedule(),
});

const serializeSchedule = option =>
  option.hasSchedule
    ? Object.fromEntries(
        option.schedule
          .map((hours, day) => [day, hours])
          .filter(([, hours]) => hours.open)
          .map(([day, hours]) => [day, { start: hours.start, end: hours.end }])
      )
    : {};

const loadConfig = () => {
  const config = props.inbox.menu_triage_config || {};
  state.enabled = config.enabled === true;
  state.menuMessage = config.menu_message || '';
  state.invalidMessage = config.invalid_message || '';
  state.confirmationMessage = config.confirmation_message || '';
  state.options = (config.options || []).map(option => {
    const hasSchedule = Object.keys(option.schedule || {}).length > 0;
    return {
      label: option.label,
      team_id: option.team_id || '',
      conversation_label: option.conversation_label || '',
      hasSchedule,
      schedule: buildSchedule(hasSchedule ? option.schedule : null),
    };
  });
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

const hasClosedAllWeek = computed(() =>
  filledOptions.value.some(
    option => option.hasSchedule && !option.schedule.some(day => day.open)
  )
);

const addOption = () => state.options.push(emptyOption());
const removeOption = index => state.options.splice(index, 1);

const save = async () => {
  if (hasUnnamedOptions.value) {
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.NAME_REQUIRED'));
    return;
  }
  if (hasClosedAllWeek.value) {
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.NO_OPEN_DAY'));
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
          schedule: serializeSchedule(option),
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
              <NextButton
                icon="i-lucide-trash-2"
                ruby
                ghost
                sm
                :disabled="state.options.length === 1"
                @click="removeOption(index)"
              />
              <div class="flex flex-col w-full gap-3 pl-9">
                <label class="flex items-center gap-2 text-sm text-n-slate-12">
                  <Switch v-model="option.hasSchedule" />
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.SCHEDULE') }}
                </label>
                <p v-if="!option.hasSchedule" class="text-xs text-n-slate-11">
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.ALWAYS_OPEN') }}
                </p>
                <div v-else class="grid gap-2">
                  <div
                    v-for="day in WEEK_DAYS"
                    :key="day"
                    class="flex flex-wrap items-center gap-3"
                  >
                    <label
                      class="flex items-center gap-2 w-32 text-sm text-n-slate-12"
                    >
                      <Checkbox v-model="option.schedule[day].open" />
                      {{ dayLabels[day] }}
                    </label>
                    <template v-if="option.schedule[day].open">
                      <Input
                        v-model="option.schedule[day].start"
                        type="time"
                        :placeholder="
                          $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.START_TIME')
                        "
                      />
                      <span class="text-sm text-n-slate-11">
                        {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.UNTIL') }}
                      </span>
                      <Input
                        v-model="option.schedule[day].end"
                        type="time"
                        :placeholder="
                          $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.END_TIME')
                        "
                      />
                    </template>
                    <span v-else class="text-sm text-n-slate-11">
                      {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.CLOSED') }}
                    </span>
                  </div>
                  <p class="text-xs text-n-slate-11">
                    {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.SCHEDULE_HELP') }}
                  </p>
                </div>
              </div>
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
