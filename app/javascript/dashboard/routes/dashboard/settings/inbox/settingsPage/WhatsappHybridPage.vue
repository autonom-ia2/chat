<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { phoneLabel, PHASE_TONES } from './whatsappHybridState';
import { useCelularDe24h, HELP_AFTER } from './useCelularDe24h';
import WhatsappHybridHeroi from './components/WhatsappHybridHeroi.vue';
import WhatsappHybridConnect from './components/WhatsappHybridConnect.vue';
import WhatsappHybridPairing from './components/WhatsappHybridPairing.vue';
import WhatsappHybridStopped from './components/WhatsappHybridStopped.vue';
import WhatsappHybridPaused from './components/WhatsappHybridPaused.vue';
import WhatsappHybridNotices from './components/WhatsappHybridNotices.vue';
import WhatsappHybridLimits from './components/WhatsappHybridLimits.vue';
import WhatsappHybridRisk from './components/WhatsappHybridRisk.vue';
import WhatsappHybridRouting from './components/WhatsappHybridRouting.vue';
import WhatsappHybridStats from './components/WhatsappHybridStats.vue';
import WhatsappHybridPause from './components/WhatsappHybridPause.vue';
import WhatsappHybridDisconnect from './components/WhatsappHybridDisconnect.vue';
import LigacoesDaCaixa from './waha/LigacoesDaCaixa.vue';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';

// Aba "WhatsApp API" da caixa WhatsApp Oficial (chat#1067): a mesma caixa ganha um segundo
// caminho de envio, usado depois de 24 horas da última mensagem do cliente.
// chat#1487 — no padrão das telas novas: herói escuro com o selo do estado, uma caixa de situação com uma ação
// principal por estado, cartões arredondados e as ações raras (pausar, desconectar) no fim, com confirmação.
// #3669: é a tela de sempre (sem a flag canal_conectado_novo); a lógica mora em useCelularDe24h, a mesma da parte
// "Depois de 24 horas" da tela nova.
const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = key => t(`INBOX_MGMT.WHATSAPP_HYBRID.${key}`);

const {
  state,
  phase,
  connected,
  paused,
  stoppedKey,
  statusKey,
  hasConnection,
  helpToo,
  now,
  qrDataUrl,
  pairingCode,
  timeLeft,
  isBusy,
  retrying,
  retry,
  connect,
  requestCode,
  reconnect,
  save,
  pause,
  resume,
  disconnect,
} = useCelularDe24h({ inbox: props.inbox, tk });

// #3868: no Preparando, a Ajuda só aparece depois de HELP_AFTER, como na parte nova: antes disso o "costuma levar até 10
// minutos" e o link diziam coisas opostas.
const preparandoDesde = ref(0);
watch(phase, atual => {
  if (atual === 'preparing' && !preparandoDesde.value) {
    preparandoDesde.value = Date.now();
  } else if (atual !== 'preparing') {
    preparandoDesde.value = 0;
  }
});
const ajudaNoPreparo = computed(
  () =>
    preparandoDesde.value > 0 && now.value - preparandoDesde.value >= HELP_AFTER
);

const statusLabel = computed(() =>
  ['loading', 'unavailable'].includes(phase.value)
    ? ''
    : tk(`STATUS.${statusKey.value}`)
);
const phaseTone = computed(
  () => PHASE_TONES[phase.value] || 'bg-n-solid-1 ring-n-weak'
);
// #3748 (D2): no Híbrido a ligação do WhatsApp entra pelo celular conectado. O bloco "Atender ligações" fica logo depois
// do "ligado", na conta com as ligações pelo painel.
const mostraLigacoes = computed(
  () => Boolean(props.inbox.whatsapp_hibrido) && hasConnection.value
);
</script>

<template>
  <div class="flex flex-col w-full max-w-3xl gap-5 py-6">
    <WhatsappHybridHeroi :status-key="statusKey" :status-label="statusLabel" />

    <div
      v-if="phase === 'loading'"
      data-hybrid-loading
      aria-busy="true"
      class="h-48 rounded-2xl bg-n-alpha-2 animate-pulse"
    >
      <span class="sr-only">{{ tk('LOADING') }}</span>
    </div>

    <section
      v-else-if="phase === 'unavailable'"
      data-hybrid-error
      role="alert"
      class="flex flex-col items-start gap-3 p-5 sm:p-6 rounded-2xl ring-1 ring-inset ring-n-weak bg-n-solid-1"
    >
      <span
        class="size-8 i-lucide-cloud-off text-n-slate-11"
        aria-hidden="true"
      />
      <h2 class="m-0 text-lg font-semibold text-n-slate-12 text-balance">
        {{
          state.noAnswer || state.resuming
            ? tk('ENGINE_DOWN')
            : tk('LOAD_ERROR')
        }}
      </h2>
      <p class="mb-0 text-base leading-relaxed text-n-slate-12">
        {{
          state.resuming
            ? tk(`ENGINE_DOWN_${state.resuming}`)
            : tk('LOAD_RETRYING')
        }}
      </p>
      <Button
        icon="i-lucide-refresh-cw"
        color="slate"
        variant="outline"
        class="min-h-11"
        :is-loading="retrying"
        :label="tk('RETRY')"
        @click="retry"
      />
      <!-- #3868: o mesmo link único da parte nova ("Está demorando?"), sem a frase acima que repetia o nome dele. -->
      <PedirAjudaAEquipe
        v-if="helpToo"
        data-hybrid-help
        discreto
        oficial
        motivo="CONEXAO_SEM_RESPOSTA"
        :rotulo="t('CANAL_24H.FORA_DO_AR.DEMORANDO')"
        :caixa="inbox"
      />
      <p class="mb-0 text-sm text-n-slate-11">
        {{ tk('OFFICIAL_KEEPS_WORKING') }}
      </p>
    </section>

    <template v-else>
      <section
        data-situacao
        :data-phase="phase"
        aria-live="polite"
        class="p-5 sm:p-6 rounded-2xl ring-1 ring-inset"
        :class="phaseTone"
      >
        <WhatsappHybridConnect
          v-if="phase === 'not_connected'"
          :is-busy="isBusy"
          @connect="connect"
        />
        <WhatsappHybridPaused
          v-else-if="paused"
          :is-busy="isBusy"
          :preparing="Boolean(state.preparing)"
          @resume="resume"
        />
        <div
          v-else-if="phase === 'preparing'"
          data-hybrid-preparing
          role="status"
          class="flex flex-col items-start gap-2"
        >
          <span
            class="size-8 i-lucide-clock-3 text-n-slate-10"
            aria-hidden="true"
          />
          <h2 class="m-0 text-lg font-semibold text-n-slate-12 text-balance">
            {{ tk('WAITING_IP.TITLE') }}
          </h2>
          <p class="mb-0 text-base leading-relaxed text-n-slate-12">
            {{ tk('WAITING_IP.HELP') }}
          </p>
          <p class="mb-0 text-base leading-relaxed text-n-slate-12">
            {{ tk('OFFICIAL_KEEPS_WORKING') }}
          </p>
          <!-- #3832: o link diz quando usar ("Está demorando?"), sem uma frase acima que repita o nome dele. #3868: só
               depois de HELP_AFTER. -->
          <PedirAjudaAEquipe
            v-if="ajudaNoPreparo"
            discreto
            oficial
            motivo="PREPARANDO_NUMERO"
            :rotulo="t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.DEMORANDO')"
            :caixa="inbox"
          />
        </div>
        <WhatsappHybridStopped
          v-else-if="phase === 'stopped'"
          :stopped-key="stoppedKey"
          :is-busy="isBusy"
          @reconnect="reconnect"
        />
        <WhatsappHybridPairing
          v-else-if="phase === 'pairing'"
          :qr-data-url="qrDataUrl"
          :time-left="timeLeft"
          :pairing-code="pairingCode"
          :is-busy="isBusy"
          @request-code="requestCode"
          @new-qr="reconnect"
        />
        <div v-else class="flex flex-col items-start gap-2">
          <span
            class="size-8"
            :class="
              connected
                ? 'i-lucide-circle-check text-n-teal-10'
                : 'i-lucide-circle-alert text-n-ruby-10'
            "
            aria-hidden="true"
          />
          <h2 class="m-0 text-lg font-semibold text-n-slate-12">
            {{
              connected
                ? tk('STATE.CONNECTED_TITLE')
                : tk('STATE.WRONG_NUMBER_TITLE')
            }}
          </h2>
          <p class="mb-0 text-base leading-relaxed text-n-slate-12">
            {{
              connected
                ? t('INBOX_MGMT.WHATSAPP_HYBRID.CONNECTED_HELP', {
                    phone: phoneLabel(state.phone),
                  })
                : t('INBOX_MGMT.WHATSAPP_HYBRID.WRONG_NUMBER', {
                    phone: phoneLabel(state.phone),
                  })
            }}
          </p>
          <!-- #3407: sem o botão, a pessoa precisava achar "Desconectar" em outro lugar e começar de novo. -->
          <Button
            v-if="phase === 'wrong_number'"
            data-hybrid-right-phone
            color="slate"
            variant="outline"
            class="min-h-11"
            :is-loading="isBusy"
            :label="tk('CONNECT_RIGHT_PHONE')"
            @click="reconnect"
          />
        </div>
      </section>

      <LigacoesDaCaixa
        v-if="mostraLigacoes"
        :key="`ligacoes-${inbox.id}`"
        data-hybrid-ligacoes
        :inbox="inbox"
      />

      <WhatsappHybridNotices
        :same-number-inboxes="state.same_number_inboxes || []"
        :show-app-reminder="connected || paused"
      />

      <template v-if="connected">
        <WhatsappHybridLimits :state="state" :now="now" />
        <WhatsappHybridRisk
          :accepted="Boolean(state.risk_accepted)"
          :is-busy="isBusy"
          @change="value => save({ risk_accepted: value })"
        />
        <WhatsappHybridRouting
          v-if="state.risk_accepted"
          :state="state"
          @save="save"
        />
        <WhatsappHybridStats :stats="state.stats" />
      </template>

      <section
        v-if="hasConnection"
        data-hybrid-more
        class="flex flex-col gap-3 pt-5 border-t border-n-weak"
      >
        <h2 class="m-0 text-base font-semibold text-n-slate-12">
          {{ tk('MORE.TITLE') }}
        </h2>
        <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
          <WhatsappHybridPause
            v-if="connected"
            :is-busy="isBusy"
            @confirm="pause"
          />
          <WhatsappHybridDisconnect
            :is-busy="isBusy"
            :give-up="phase === 'preparing'"
            :stopped="phase === 'stopped'"
            @confirm="disconnect"
          />
        </div>
      </section>
    </template>
  </div>
</template>
