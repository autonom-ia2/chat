<script setup>
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import PedirAjudaPorEmail from '../components/PedirAjudaPorEmail.vue';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';
import TrazerConversas from 'dashboard/components-next/conversa-canal/trazer-conversas/TrazerConversas.vue';
import AvisoMesmoCelular from 'dashboard/components-next/conversa-canal/faixa-whatsapp/AvisoMesmoCelular.vue';
import BloqueioDoWhatsapp from 'dashboard/components-next/conversa-canal/faixa-whatsapp/BloqueioDoWhatsapp.vue';
import { useConexaoPorQr } from './useConexaoPorQr';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
  // #3326: quem recebeu convite e o membro da caixa usam esta mesma tela, cada um com a API dele.
  api: {
    type: Object,
    default: null,
  },
});
const { t } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (key, params) => t(`INBOX_MGMT.WAHA_CONNECTION.${key}`, params);

// #3651: a lógica da conexão mora em useConexaoPorQr, que a jornada de Adicionar canal também usa.
const {
  status,
  connectedNumber,
  inboxNumber,
  inboxPhone,
  isExpired,
  isStopped,
  isBlocked,
  isFinishing,
  lostAccess,
  statusMeta,
  connected,
  wrongPhone,
  problem,
  helpToo,
  isReconnecting,
  choosing,
  noAnswer,
  wasOut,
  switchedNumber,
  sawBan,
  neverSeenConnected,
  ban,
  canChangeNumber,
  askNames,
  otherPerson,
  blockReason,
  otherInbox,
  canOpenOther,
  isShowingCode,
  pairingCode,
  askingCode,
  showCode,
  isQrLate,
  canUseCode,
  stuckAlone,
  stalled,
  codeFailed,
  qrDataUrl,
  otherNumber,
  sameNumber,
  timeLeft,
  tapReconnect,
  connectOtherNumber,
  connectSameNumber,
  cancelChoice,
  requestCode,
  openOther,
  tryAgainBlocked,
  goHome,
  openConversations,
} = useConexaoPorQr(props);
</script>

<template>
  <div class="py-6">
    <div
      class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
    >
      <div class="flex items-center gap-3 min-w-0">
        <span
          class="flex items-center justify-center rounded-full shrink-0 size-10 bg-n-alpha-2"
        >
          <span class="i-lucide-message-circle size-5 text-n-slate-11" />
        </span>
        <div
          class="flex flex-wrap items-center min-w-0 text-sm font-medium gap-x-2 gap-y-1 text-n-slate-12"
        >
          <span>{{ connectedNumber || inbox.name }}</span>
          <span
            v-if="!isExpired && !isBlocked && !lostAccess"
            class="inline-flex items-center gap-1 px-2 py-0.5 text-xs font-medium rounded-md"
            :class="statusMeta.tone"
          >
            <span class="rounded-full size-1.5 bg-current" />
            {{ tk(`STATUS.${statusMeta.key}`) }}
          </span>
        </div>
      </div>

      <!-- #3407 E18: o convite foi desfeito, ou a pessoa saiu da caixa, com a tela aberta. Acabou aqui: diz quem resolve. -->
      <div
        v-if="lostAccess"
        role="alert"
        data-conexao="sem-acesso"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-lock" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_ACESSO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_ACESSO_AJUDA', {
              caixa: inbox.name,
            })
          }}
        </p>
        <NextButton
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VOLTAR')"
          @click="goHome"
        />
      </div>

      <!-- Quem gerencia e quem recebeu convite podem trocar o número da caixa: o sistema só avisa, e a pessoa escolhe. -->
      <div
        v-else-if="connected && wrongPhone"
        role="alert"
        data-conexao="outro-numero"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center rounded-lg bg-n-amber-3"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRO_NUMERO') }}
        </p>
        <div class="text-sm leading-6 text-n-slate-12">
          <p class="mb-0">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTADO_AGORA', {
                numero: connectedNumber,
              })
            }}
          </p>
          <p class="mb-0">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_DA_CAIXA', {
                numero: inboxNumber,
              })
            }}
          </p>
        </div>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRO_NUMERO_AJUDA', {
              numero: inboxNumber,
            })
          }}
        </p>
        <p
          v-if="problem === 'failed'"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11 !text-n-slate-12 !outline-n-slate-9"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTAR_CERTO')"
          @click="tapReconnect"
        />
        <PedirAjudaAEquipe
          v-if="problem === 'failed'"
          discreto
          motivo="NAO_CONECTA"
          :caixa="inbox"
        />
      </div>

      <TrazerConversas
        v-else-if="connected || (choosing && noAnswer)"
        v-slot="{ adiou }"
        :inbox="inbox"
        :acabou-de-voltar="wasOut"
        :na-aba="!props.api"
        @ver-conversas="openConversations"
        @escolhendo="choosing = $event"
      >
        <div
          v-if="wasOut && !adiou"
          data-conexao="pronto"
          class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
        >
          <span class="size-8 text-n-teal-11 i-lucide-circle-check" />
          <p class="mb-0 text-base font-medium text-n-slate-12">
            <template v-if="switchedNumber">
              {{
                t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO', {
                  numero: connectedNumber,
                })
              }}
            </template>
            <template v-else-if="sawBan">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_TITULO') }}
            </template>
            <template v-else>
              {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO') }}
            </template>
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-11">
            <template v-if="switchedNumber">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO_AJUDA') }}
            </template>
            <template v-else-if="sawBan">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO') }}
            </template>
            <template v-else>
              {{
                neverSeenConnected
                  ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_PRIMEIRA')
                  : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_AJUDA')
              }}
            </template>
          </p>
          <NextButton
            class="min-h-11"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VER_CONVERSAS')"
            @click="openConversations"
          />
        </div>

        <div
          v-else
          class="flex items-center gap-2 px-4 py-3 text-sm rounded-lg text-n-teal-11 bg-n-teal-3"
        >
          <span class="i-lucide-circle-check size-4" />
          {{ tk('CONNECTED_HELP') }}
        </div>
      </TrazerConversas>

      <!-- #3419: o WhatsApp bloqueou o número. QR Code não resolve: a tela diz até quando e o que dá para fazer. -->
      <BloqueioDoWhatsapp
        v-else-if="ban"
        :ate="ban.until"
        :causa="ban.cause"
        :numero="inboxNumber"
        :liberado="ban.released"
        :pode-trocar="canChangeNumber"
        :a-quem="askNames"
        :trocando="isReconnecting"
        @trocar="connectOtherNumber"
        @antigo="connectSameNumber"
      />

      <!-- #3419: a conexão parou por um problema do nosso lado (o motor precisa de ajuste). Nada a fazer: volta sozinha. -->
      <div
        v-else-if="status === 'engine_issue'"
        role="status"
        data-conexao="nosso-lado"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-wrench" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.TITULO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.AJUDA') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
        </p>
        <PedirAjudaAEquipe discreto motivo="PROBLEMA_NOSSO" :caixa="inbox" />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <!-- #3451: a caixa já existe, e a conexão espera o IP próprio do número. Nada a fazer: a tela muda sozinha. Espera de horas:
           ícone parado (não gira), o que fazer até lá e com quem falar. -->
      <div
        v-else-if="status === 'preparing'"
        role="status"
        data-conexao="preparando"
        class="flex flex-col items-start gap-2 px-5 py-6 border rounded-lg border-n-weak"
      >
        <span
          class="i-lucide-clock-3 size-8 text-n-slate-10"
          aria-hidden="true"
        />
        <p class="mb-0 text-lg font-semibold text-n-slate-12 text-balance">
          {{ tk('WAITING_IP.TITLE') }}
        </p>
        <p class="mb-0 text-base leading-relaxed text-n-slate-12">
          {{ tk('WAITING_IP.HELP') }}
        </p>
        <p class="mb-0 text-base leading-relaxed text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
        </p>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ tk('WAITING_IP.TEAM') }}
        </p>
        <!-- #3832: o link diz quando usar ("Está demorando?"), sem uma frase acima que repita o nome dele. -->
        <PedirAjudaAEquipe
          discreto
          motivo="PREPARANDO_NUMERO"
          :rotulo="t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.DEMORANDO')"
          :caixa="inbox"
        />
      </div>

      <!-- #3407 E14: quem gerencia já está conectando. O membro acompanha o mesmo pedido, sem botão. -->
      <div
        v-else-if="otherPerson !== null"
        role="status"
        data-conexao="outra-pessoa"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-8 text-n-slate-10"
        />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{
            otherPerson
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRA_PESSOA', {
                  nome: otherPerson,
                })
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRA_PESSOA_SEM_NOME')
          }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRA_PESSOA_AJUDA') }}
        </p>
      </div>

      <!-- #3407 E11: o motor não respondeu ao toque. A tela tenta sozinha a cada minuto e diz de quem é o problema. -->
      <div
        v-else-if="problem === 'engine'"
        role="status"
        data-conexao="motor-fora"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-cloud-off" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOTOR_FORA') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOTOR_FORA_AJUDA') }}
        </p>
        <PedirAjudaAEquipe
          v-if="helpToo"
          discreto
          motivo="CONEXAO_SEM_RESPOSTA"
          :caixa="inbox"
        />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <!-- #3407: o toque não deu, nem repetido sozinho. A tela continua tentando a cada minuto; o botão fica em segundo plano. -->
      <div
        v-else-if="problem === 'failed'"
        role="status"
        data-conexao="nao-deu"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU_TITULO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU_AJUDA') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.TENTAR_AGORA')"
          @click="tapReconnect"
        />
        <PedirAjudaAEquipe discreto motivo="NAO_CONECTA" :caixa="inbox" />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <div
        v-else-if="isExpired && wrongPhone"
        data-conexao="celular-errado"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p role="alert" class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.ERRADO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.ERRADO_AJUDA', {
              numero: inboxNumber,
            })
          }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
          @click="tapReconnect"
        />
      </div>

      <div
        v-else-if="isExpired"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          class="size-8 text-n-slate-10"
          :class="isStopped ? 'i-lucide-unplug' : 'i-lucide-timer-off'"
        />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          <template v-if="!isStopped">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VENCEU') }}
          </template>
          <template v-else-if="neverSeenConnected">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO') }}
          </template>
          <template v-else>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO') }}
          </template>
        </p>
        <AvisoMesmoCelular :caixa="inbox.name" />
        <ol
          v-if="isStopped"
          class="max-w-md mb-0 text-sm leading-6 text-start list-decimal ps-5 text-n-slate-12"
        >
          <li>
            {{
              inboxNumber
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_CELULAR', {
                    numero: inboxNumber,
                  })
                : t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_CELULAR_SEM_NUMERO'
                  )
            }}
          </li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_ABRIR') }}</li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_BOTAO') }}</li>
        </ol>
        <p v-else class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VENCEU_AJUDA') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="
            isStopped
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_QR')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')
          "
          @click="tapReconnect"
        />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <div
        v-else-if="isBlocked"
        role="alert"
        :data-conexao="blockReason ? `numero-${blockReason}` : 'nao-confere'"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <template v-if="blockReason === 'same_account' && otherInbox">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CAIXA', {
                outra: otherInbox.name,
              })
            }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              canOpenOther
                ? t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CAIXA_AJUDA',
                    { outra: otherInbox.name }
                  )
                : t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CAIXA_PEDIR',
                    { outra: otherInbox.name }
                  )
            }}
          </p>
          <NextButton
            v-if="canOpenOther"
            class="min-h-11"
            :label="
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.ABRIR_OUTRA_CAIXA', {
                outra: otherInbox.name,
              })
            "
            @click="openOther"
          />
        </template>
        <template v-else-if="blockReason === 'other_account'">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CONTA') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CONTA_AJUDA')
            }}
          </p>
          <PedirAjudaPorEmail
            caso="other_account"
            :numero="inboxPhone || inbox.waha_phone_number"
            :caixa="inbox"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PEDIR_AJUDA')"
            centrado
          >
            <NextButton
              :is-loading="isReconnecting"
              class="min-h-11"
              :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.JA_APAGUEI')"
              @click="tryAgainBlocked"
            />
            <template #depois>
              <p class="max-w-md mb-0 text-sm text-n-slate-11">
                {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONFERE_SOZINHA') }}
              </p>
            </template>
          </PedirAjudaPorEmail>
        </template>
        <template v-else-if="blockReason === 'outside'">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRO_SISTEMA') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              t(
                'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRO_SISTEMA_AJUDA'
              )
            }}
          </p>
          <PedirAjudaPorEmail
            caso="outside"
            :numero="inboxPhone || inbox.waha_phone_number"
            :caixa="inbox"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PEDIR_AJUDA')"
            principal
            centrado
          >
            <template #depois>
              <p class="max-w-md mb-0 text-sm text-n-slate-11">
                {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONFERE_SOZINHA') }}
              </p>
            </template>
          </PedirAjudaPorEmail>
        </template>
        <template v-else>
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_CONFERE') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_CONFERE_AJUDA') }}
          </p>
          <PedirAjudaAEquipe principal motivo="NAO_CONFERE" :caixa="inbox" />
        </template>
      </div>

      <div
        v-else-if="noAnswer"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-cloud-off" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA_AJUDA') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_QR')"
          @click="tapReconnect"
        />
        <PedirAjudaAEquipe
          discreto
          motivo="CONEXAO_SEM_RESPOSTA"
          :caixa="inbox"
        />
      </div>

      <!-- #3407 E13: o código de pareamento, digitado no celular do número da caixa. Só aquele número consegue usar. -->
      <div
        v-else-if="isShowingCode && status === 'awaiting_scan'"
        data-conexao="codigo"
        class="flex flex-col items-center gap-3 px-4 py-6 text-center border rounded-lg border-n-weak"
      >
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_TITULO') }}
        </p>
        <p
          data-pairing-code
          role="status"
          class="mb-0 font-mono text-3xl font-semibold tracking-widest text-n-slate-12"
        >
          {{ pairingCode }}
        </p>
        <ol
          class="max-w-md mb-0 text-sm leading-6 text-start list-decimal ps-5 text-n-slate-12"
        >
          <li>
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR', {
                numero: inboxNumber,
              })
            }}
          </li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_PASSO_ABRIR') }}
          </li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_PASSO_DIGITAR') }}
          </li>
        </ol>
        <div class="flex flex-col w-full gap-2 sm:flex-row sm:justify-center">
          <NextButton
            class="min-h-11"
            icon="i-lucide-rotate-ccw"
            color="slate"
            variant="outline"
            :is-loading="askingCode"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRO_CODIGO')"
            @click="requestCode"
          />
          <NextButton
            class="min-h-11"
            icon="i-lucide-qr-code"
            color="slate"
            variant="outline"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VOLTAR_AO_QR')"
            @click="showCode = false"
          />
        </div>
      </div>

      <!-- #3407 E13: o QR Code não chegou. O código resolve sem ele; sem número na caixa, só pedir outro. -->
      <div
        v-else-if="(isQrLate && canUseCode) || (stuckAlone && !canUseCode)"
        data-conexao="qr-demorando"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-hourglass" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.QR_DEMORANDO') }}
        </p>
        <p v-if="!codeFailed" class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            canUseCode
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.QR_DEMORANDO_CODIGO')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.QR_DEMORANDO_AJUDA')
          }}
        </p>
        <p
          v-if="codeFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          <span class="md:hidden">{{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU_CELULAR')
          }}</span>
          <span class="hidden md:inline">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU') }}
          </span>
        </p>
        <div class="flex flex-col w-full gap-2 sm:flex-row sm:justify-center">
          <NextButton
            v-if="canUseCode && !codeFailed"
            class="min-h-11"
            icon="i-lucide-keyboard"
            :is-loading="askingCode"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.USAR_CODIGO')"
            @click="requestCode"
          />
          <NextButton
            class="min-h-11"
            :is-loading="isReconnecting"
            icon="i-lucide-refresh-cw"
            :color="canUseCode && !codeFailed ? 'slate' : 'blue'"
            :variant="canUseCode && !codeFailed ? 'outline' : 'solid'"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
            @click="tapReconnect"
          />
        </div>
        <PedirAjudaAEquipe
          v-if="!canUseCode"
          discreto
          motivo="QR_NAO_VEIO"
          :caixa="inbox"
        />
      </div>

      <div
        v-else-if="!qrDataUrl || isFinishing"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          v-if="stalled"
          class="size-8 text-n-amber-11 i-lucide-hourglass"
        />
        <span
          v-else
          class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-8 text-n-slate-10"
        />
        <template v-if="status === 'unknown'">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VERIFICANDO') }}
          </p>
        </template>
        <template v-else-if="isFinishing">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTANDO') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              stalled
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.DEMORANDO_AJUDA')
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTANDO_AJUDA')
            }}
          </p>
        </template>
        <template v-else>
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PREPARANDO') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              stalled
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.DEMORANDO_SOZINHO')
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PREPARANDO_AJUDA')
            }}
          </p>
        </template>
        <div
          v-if="stalled"
          class="flex flex-col w-full sm:flex-row sm:justify-center"
        >
          <NextButton
            :is-loading="isReconnecting"
            class="min-h-11"
            icon="i-lucide-refresh-cw"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.RECOMECAR')"
            @click="tapReconnect"
          />
        </div>
        <PedirAjudaAEquipe
          v-if="stalled && status !== 'unknown' && !isFinishing"
          discreto
          motivo="QR_NAO_VEIO"
          :caixa="inbox"
        />
      </div>

      <div
        v-else
        class="flex flex-col items-center gap-3 px-4 py-6 text-center border rounded-lg border-n-weak"
      >
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{
            otherNumber
              ? t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.APONTE_OUTRO')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.APONTE')
          }}
        </p>
        <AvisoMesmoCelular
          :caixa="inbox.name"
          :com-codigo="canUseCode && !codeFailed"
          :outro-numero="otherNumber"
        />
        <!-- No celular, o código é o caminho de quem está no mesmo aparelho: vem logo abaixo do aviso, como botão principal. -->
        <div v-if="canUseCode && !codeFailed" class="w-full md:hidden">
          <NextButton
            class="w-full min-h-11"
            icon="i-lucide-keyboard"
            :is-loading="askingCode"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.USAR_CODIGO')"
            @click="requestCode"
          />
        </div>
        <div
          class="flex items-center justify-center bg-white rounded-lg size-[240px] p-2"
        >
          <img :src="qrDataUrl" alt="QR Code" class="size-full" />
        </div>
        <p
          v-if="timeLeft"
          class="mb-0 text-sm font-medium tabular-nums text-n-slate-12"
        >
          {{ tk('TIME_LEFT', { time: timeLeft }) }}
        </p>
        <ol
          class="max-w-md mb-0 text-sm leading-6 text-start list-decimal ps-5 text-n-slate-12"
        >
          <li>
            <template v-if="otherNumber">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NO_CELULAR_OUTRO') }}
            </template>
            <template v-else>
              {{
                inboxNumber
                  ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR', {
                      numero: inboxNumber,
                    })
                  : t(
                      'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR_SEM_NUMERO'
                    )
              }}
            </template>
          </li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.TOQUE_EM') }}</li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTAR_APARELHO') }}
          </li>
        </ol>
        <p class="mb-0 text-sm text-n-slate-11">{{ tk('HINT') }}</p>
        <p
          v-if="codeFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          <span class="md:hidden">{{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU_CELULAR')
          }}</span>
          <span class="hidden md:inline">
            {{
              t(
                'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU_COMPUTADOR'
              )
            }}
          </span>
        </p>
        <div class="flex flex-col w-full gap-2 sm:flex-row sm:justify-center">
          <div v-if="canUseCode && !codeFailed" class="hidden md:block">
            <NextButton
              class="min-h-11"
              icon="i-lucide-keyboard"
              color="slate"
              variant="outline"
              :is-loading="askingCode"
              :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.USAR_CODIGO')"
              @click="requestCode"
            />
          </div>
          <NextButton
            class="min-h-11"
            :is-loading="isReconnecting"
            icon="i-lucide-refresh-cw"
            color="slate"
            variant="outline"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
            @click="tapReconnect"
          />
          <NextButton
            v-if="otherNumber || sameNumber"
            class="min-h-11"
            icon="i-lucide-chevron-left"
            color="slate"
            variant="outline"
            :label="
              otherNumber
                ? t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.DESISTIR')
                : t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CANCELAR')
            "
            @click="cancelChoice"
          />
        </div>
      </div>
    </div>
  </div>
</template>
