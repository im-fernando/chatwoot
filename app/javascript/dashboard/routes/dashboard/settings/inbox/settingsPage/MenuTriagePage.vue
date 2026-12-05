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
  schedules: [],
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
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.0'),
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.1'),
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.2'),
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.3'),
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.4'),
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.5'),
  t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DAY_NAMES.6'),
]);

const ALL_DAYS = [...WEEK_DAYS];
const WEEKDAYS = [1, 2, 3, 4, 5];

// While editing, a schedule is a list of ranges: days sharing the same hours (e.g. Mon–Fri
// 07:00–18:00, Sat 07:00–12:00). The backend stores one entry per open weekday, so ranges are
// rebuilt on load by grouping days with identical hours.
const rangesFromDays = (days = {}) => {
  const ranges = [];
  WEEK_DAYS.filter(day => days[day]).forEach(day => {
    const { start = '', end = '' } = days[day];
    const range = ranges.find(r => r.start === start && r.end === end);
    if (range) range.days.push(day);
    else ranges.push({ days: [day], start, end });
  });
  return ranges.length ? ranges : [{ days: [...ALL_DAYS], start: '', end: '' }];
};

const daysFromRanges = ranges =>
  Object.fromEntries(
    ranges.flatMap(range =>
      range.days.map(day => [day, { start: range.start, end: range.end }])
    )
  );

const newScheduleId = () =>
  `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;

const emptySchedule = () => ({
  id: newScheduleId(),
  name: '',
  ranges: [{ days: [...ALL_DAYS], start: '', end: '' }],
});

const expandedSchedules = ref(new Set());
const isExpanded = schedule => expandedSchedules.value.has(schedule.id);
const toggleExpanded = schedule => {
  const next = new Set(expandedSchedules.value);
  if (next.has(schedule.id)) next.delete(schedule.id);
  else next.add(schedule.id);
  expandedSchedules.value = next;
};

const sortDays = days =>
  [...days].sort((a, b) => WEEK_DAYS.indexOf(a) - WEEK_DAYS.indexOf(b));

const daysSummary = days => {
  const sorted = sortDays(days);
  if (sorted.length === 7)
    return t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.EVERY_DAY');
  const positions = sorted.map(day => WEEK_DAYS.indexOf(day));
  const contiguous = positions.every(
    (pos, i) => !i || pos === positions[i - 1] + 1
  );
  if (contiguous && sorted.length >= 3) {
    return `${dayLabels.value[sorted[0]]}–${dayLabels.value[sorted.at(-1)]}`;
  }
  return sorted.map(day => dayLabels.value[day]).join(', ');
};

const hoursSummary = range =>
  !range.start || !range.end || range.start === range.end
    ? t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.ALL_DAY')
    : `${range.start}–${range.end}`;

const scheduleSummary = schedule =>
  schedule.ranges
    .filter(range => range.days.length)
    .map(range => `${daysSummary(range.days)} ${hoursSummary(range)}`)
    .join(' · ');

// A weekday belongs to a single range, so chips taken by another range are disabled.
const dayTakenElsewhere = (schedule, range, day) =>
  schedule.ranges.some(other => other !== range && other.days.includes(day));

const toggleRangeDay = (range, day) => {
  range.days = range.days.includes(day)
    ? range.days.filter(d => d !== day)
    : sortDays([...range.days, day]);
};

const setRangeDays = (schedule, range, days) => {
  range.days = days.filter(day => !dayTakenElsewhere(schedule, range, day));
};

const addRange = schedule => {
  const used = schedule.ranges.flatMap(range => range.days);
  schedule.ranges.push({
    days: ALL_DAYS.filter(day => !used.includes(day)),
    start: '',
    end: '',
  });
};

const removeRange = (schedule, index) => schedule.ranges.splice(index, 1);

const emptyOption = () => ({
  label: '',
  team_id: '',
  conversation_label: '',
  schedule_ids: [],
});

const loadConfig = () => {
  const config = props.inbox.menu_triage_config || {};
  state.enabled = config.enabled === true;
  state.menuMessage = config.menu_message || '';
  state.invalidMessage = config.invalid_message || '';
  state.confirmationMessage = config.confirmation_message || '';
  state.schedules = (config.schedules || []).map(schedule => ({
    id: schedule.id,
    name: schedule.name,
    ranges: rangesFromDays(schedule.days),
  }));
  expandedSchedules.value = new Set();
  state.options = (config.options || []).map(option => ({
    label: option.label,
    team_id: option.team_id || '',
    conversation_label: option.conversation_label || '',
    schedule_ids: option.schedule_ids || [],
  }));
  if (!state.options.length) state.options = [emptyOption()];
};

onMounted(() => {
  store.dispatch('teams/get');
  store.dispatch('labels/get');
  loadConfig();
});
watch(() => props.inbox.id, loadConfig);

const addSchedule = () => {
  const schedule = emptySchedule();
  state.schedules.push(schedule);
  toggleExpanded(schedule);
};
const removeSchedule = index => {
  const [removed] = state.schedules.splice(index, 1);
  state.options.forEach(option => {
    option.schedule_ids = option.schedule_ids.filter(id => id !== removed.id);
  });
};

const toggleSchedule = (option, scheduleId) => {
  option.schedule_ids = option.schedule_ids.includes(scheduleId)
    ? option.schedule_ids.filter(id => id !== scheduleId)
    : [...option.schedule_ids, scheduleId];
};

// Rows left completely blank are dropped; a row with a team or label needs a sector name.
const filledOptions = computed(() =>
  state.options.filter(option => option.label.trim())
);
const hasUnnamedOptions = computed(() =>
  state.options.some(
    option =>
      !option.label.trim() &&
      (option.team_id ||
        option.conversation_label ||
        option.schedule_ids.length)
  )
);
const hasInvalidSchedules = computed(() =>
  state.schedules.some(
    schedule =>
      !schedule.name.trim() || !schedule.ranges.some(range => range.days.length)
  )
);

const addOption = () => state.options.push(emptyOption());
const removeOption = index => state.options.splice(index, 1);

const save = async () => {
  if (hasInvalidSchedules.value) {
    useAlert(t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.INVALID'));
    return;
  }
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
        schedules: state.schedules.map(schedule => ({
          id: schedule.id,
          name: schedule.name.trim(),
          days: daysFromRanges(schedule.ranges),
        })),
        options: filledOptions.value.map(option => ({
          label: option.label.trim(),
          team_id: option.team_id ? Number(option.team_id) : null,
          conversation_label: option.conversation_label,
          schedule_ids: option.schedule_ids,
        })),
      },
    });
    expandedSchedules.value = new Set();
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
              {{ $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.LABEL') }}
            </span>
            <p class="text-xs text-n-slate-11">
              {{ $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.HELP') }}
            </p>
            <div
              v-for="(schedule, index) in state.schedules"
              :key="schedule.id"
              class="flex flex-col gap-3 p-3 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak"
            >
              <div v-if="!isExpanded(schedule)" class="flex items-center gap-3">
                <div class="flex flex-col flex-1 min-w-0">
                  <span class="text-sm font-medium text-n-slate-12">
                    {{
                      schedule.name ||
                      $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.UNNAMED')
                    }}
                  </span>
                  <span class="text-xs text-n-slate-11 truncate">
                    {{ scheduleSummary(schedule) }}
                  </span>
                </div>
                <NextButton
                  icon="i-lucide-pencil"
                  slate
                  ghost
                  sm
                  @click="toggleExpanded(schedule)"
                />
                <NextButton
                  icon="i-lucide-trash-2"
                  ruby
                  ghost
                  sm
                  @click="removeSchedule(index)"
                />
              </div>
              <template v-else>
                <Input
                  v-model="schedule.name"
                  :label="$t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.NAME')"
                  :placeholder="
                    $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.NAME_PLACEHOLDER')
                  "
                />
                <div
                  v-for="(range, rangeIndex) in schedule.ranges"
                  :key="rangeIndex"
                  class="flex flex-wrap items-center gap-3 p-2 rounded-lg bg-n-slate-2"
                >
                  <div class="flex flex-wrap items-center gap-1">
                    <button
                      v-for="day in WEEK_DAYS"
                      :key="day"
                      type="button"
                      :disabled="dayTakenElsewhere(schedule, range, day)"
                      class="w-11 py-1 rounded-lg text-xs font-medium outline outline-1 -outline-offset-1 disabled:opacity-30 disabled:cursor-not-allowed"
                      :class="
                        range.days.includes(day)
                          ? 'bg-n-blue-9 text-white outline-n-blue-9'
                          : 'bg-n-surface-1 text-n-slate-11 outline-n-weak'
                      "
                      @click="toggleRangeDay(range, day)"
                    >
                      {{ dayLabels[day] }}
                    </button>
                    <NextButton
                      :label="$t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.ALL_DAYS')"
                      xs
                      slate
                      link
                      @click="setRangeDays(schedule, range, ALL_DAYS)"
                    />
                    <NextButton
                      :label="$t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.WEEKDAYS')"
                      xs
                      slate
                      link
                      @click="setRangeDays(schedule, range, WEEKDAYS)"
                    />
                  </div>
                  <div class="flex items-center gap-2">
                    <Input v-model="range.start" type="time" />
                    <span class="text-sm text-n-slate-11">
                      {{ $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.UNTIL') }}
                    </span>
                    <Input v-model="range.end" type="time" />
                    <NextButton
                      icon="i-lucide-x"
                      slate
                      ghost
                      xs
                      :disabled="schedule.ranges.length === 1"
                      @click="removeRange(schedule, rangeIndex)"
                    />
                  </div>
                </div>
                <p class="text-xs text-n-slate-11">
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.RANGE_HELP') }}
                </p>
                <div class="flex items-center gap-2">
                  <NextButton
                    icon="i-lucide-plus"
                    :label="$t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.ADD_RANGE')"
                    xs
                    slate
                    faded
                    @click="addRange(schedule)"
                  />
                  <div class="flex-1" />
                  <NextButton
                    icon="i-lucide-trash-2"
                    ruby
                    ghost
                    xs
                    @click="removeSchedule(index)"
                  />
                  <NextButton
                    :label="$t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.DONE')"
                    xs
                    @click="toggleExpanded(schedule)"
                  />
                </div>
              </template>
            </div>
            <div>
              <NextButton
                icon="i-lucide-plus"
                sm
                slate
                faded
                :label="$t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.ADD')"
                @click="addSchedule"
              />
            </div>
          </div>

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
              <div class="flex flex-wrap items-center w-full gap-2 pl-9">
                <span class="text-sm text-n-slate-12">
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.SCHEDULES') }}
                </span>
                <button
                  v-for="schedule in state.schedules"
                  :key="schedule.id"
                  type="button"
                  class="px-2 py-1 rounded-lg text-xs font-medium outline outline-1 -outline-offset-1"
                  :class="
                    option.schedule_ids.includes(schedule.id)
                      ? 'bg-n-blue-9 text-white outline-n-blue-9'
                      : 'bg-n-surface-1 text-n-slate-11 outline-n-weak'
                  "
                  @click="toggleSchedule(option, schedule.id)"
                >
                  {{
                    schedule.name ||
                    $t('INBOX_MGMT.MENU_TRIAGE.SCHEDULES.UNNAMED')
                  }}
                </button>
                <span
                  v-if="!option.schedule_ids.length"
                  class="text-xs text-n-slate-11"
                >
                  {{ $t('INBOX_MGMT.MENU_TRIAGE.OPTIONS.ALWAYS_OPEN') }}
                </span>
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
