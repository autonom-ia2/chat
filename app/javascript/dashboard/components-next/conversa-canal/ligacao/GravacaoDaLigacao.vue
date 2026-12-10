<script setup>
// A gravação da ligação de voz do WhatsApp no cartão da conversa (#3508). Ordem: o resumo (o valor), o
// player de áudio da conversa com o "Baixar" ao lado, e o que foi dito, recolhido. Sem áudio, diz o
// que está acontecendo e dá o caminho (anotar o combinado). Sem resumo por causa da chave da OpenAI,
// o administrador tem um passo; o atendente sabe a quem pedir.
// #3530: quem vê os custos da conta (financial_view) tem "Ver custo na Gestão de IA", que abre a tela dos gastos da IA.
// O custo não vem na ligação (ela vai para todo mundo da conta): o link só aparece quando essa tela abre para a pessoa.
import { computed, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { getUserPermissions } from 'dashboard/helper/permissionsHelper';
import {
  isCrmKanbanEnabled,
  routeIsAccessibleFor,
} from 'dashboard/helper/routeHelpers';
import { useMapGetter } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { useConversaDaTela } from '../conversaDaTela';
import AudioDoWhatsapp from '../audio/AudioDoWhatsapp.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { enderecoParaBaixar } from '../midia/enderecoParaBaixar';
import {
  ANOTAR_LIGACAO,
  PROBLEMAS_DA_CHAVE,
  TEXTOS_DA_CHAVE,
  destinoDaChave,
  gravacaoDaLigacao,
  nomeDeQuemAdministra,
  nomeNaFala,
  tempoDaFala,
} from './ligacao';
import { useResumoPedido } from './useResumoPedido';

const props = defineProps({
  call: { type: Object, required: true },
  conversationId: { type: Number, default: null },
  hora: { type: String, default: '' },
  // #3530: quem atendeu a ligação (a agente de IA ou a pessoa do painel), o nome que a linha da ligação já traz.
  quemAtendeu: { type: String, default: '' },
  // #3606 (P6): a ligação da agente de IA já tem o resumo e o que foi dito, feitos das falas. Sem o áudio, nada se
  // perdeu: o texto diz isso e anotar vira um extra, não o passo principal.
  comResumoDasFalas: { type: Boolean, default: false },
});

const { t } = useI18n();
const router = useRouter();
// Quem troca a chave da conta: o administrador ou a função com integration_manage.
const resolveAChave = usePermissionGranted('integration_manage');
const agentes = useMapGetter('agents/getAgents');
const veCusto = usePermissionGranted('financial_view');
const usuario = useMapGetter('getCurrentUser');
const contaId = useMapGetter('getCurrentAccountId');
// A Gestão de IA mora no CRM e só abre com a IA do CRM ligada e para quem a rota aceita: sem isso, o link levaria para
// uma tela que manda a pessoa de volta.
const linkDoCusto = computed(() => {
  if (!veCusto.value || !isCrmKanbanEnabled()) return null;
  if (window.globalConfig?.CRM_AI_ENABLED !== 'true') return null;
  const rota = router.resolve({
    name: 'crm_ai_usage_index',
    params: { accountId: contaId.value },
  });
  const permissoes = getUserPermissions(usuario.value, contaId.value);
  return routeIsAccessibleFor(rota, permissoes) ? rota.href : null;
});
const globalConfig = useMapGetter('globalConfig/get');
const player = useTemplateRef('player');
const conversa = useConversaDaTela();

const estado = computed(() => gravacaoDaLigacao(props.call));
const marca = computed(() => globalConfig.value?.installationName || '');
const avisada = computed(() => estado.value.avisada && !!marca.value);
const quemAdministra = computed(
  () =>
    nomeDeQuemAdministra(agentes.value) ||
    t('LIGACAO_NO_PAINEL.GRAVACAO.QUEM_ADMINISTRA')
);
const aberta = ref(false);
const {
  pedido: resumoPedido,
  pedindo,
  pedidoFalhou,
  pedir: tentarDeNovo,
} = useResumoPedido(() => props.call.id, estado);
const resumo = computed(() =>
  resumoPedido.value ? 'fazendo' : estado.value.resumo
);
const problemaDaChave = computed(() =>
  PROBLEMAS_DA_CHAVE.includes(resumo.value)
);

const anexo = computed(() => ({
  id: props.call.id,
  dataUrl: props.call.recordingUrl,
  fileType: 'audio',
  meta: { isVoiceMessage: false },
}));
const linkParaBaixar = computed(() =>
  enderecoParaBaixar(props.call.recordingUrl)
);

const pontos = computed(() =>
  [
    { rotulo: t('LIGACAO_NO_PAINEL.GRAVACAO.QUIS'), texto: estado.value.quis },
    {
      rotulo: t('LIGACAO_NO_PAINEL.GRAVACAO.COMBINADO'),
      texto: estado.value.combinado,
    },
  ].filter(ponto => ponto.texto)
);

const parouEm = computed(() =>
  estado.value.parouEm
    ? t('LIGACAO_NO_PAINEL.GRAVACAO.PARCIAL', {
        tempo: tempoDaFala(estado.value.parouEm),
      })
    : t('LIGACAO_NO_PAINEL.GRAVACAO.PARCIAL_SEM_TEMPO')
);

const textoSemAudio = computed(() => {
  if (props.comResumoDasFalas && estado.value.estado === 'nao_gravada')
    return t('LIGACAO_NO_PAINEL.CONVERSA.NAO_GRAVADA_COM_FALAS');
  const avisadaSufixo = avisada.value ? '_AVISADA' : '';
  if (estado.value.estado === 'atrasada') {
    return t(`LIGACAO_NO_PAINEL.GRAVACAO.ATRASADA_TEXTO${avisadaSufixo}`, {
      marca: marca.value,
    });
  }
  return t(`LIGACAO_NO_PAINEL.GRAVACAO.NAO_GRAVADA_TEXTO${avisadaSufixo}`, {
    marca: marca.value,
  });
});

const TITULOS_SEM_AUDIO = {
  a_caminho: 'LIGACAO_NO_PAINEL.GRAVACAO.A_CAMINHO',
  atrasada: 'LIGACAO_NO_PAINEL.GRAVACAO.ATRASADA',
  nao_gravada: 'LIGACAO_NO_PAINEL.GRAVACAO.NAO_GRAVADA',
};

const CHAVE = TEXTOS_DA_CHAVE;

const anotar = () =>
  emitter.emit(
    ANOTAR_LIGACAO,
    t('LIGACAO_NO_PAINEL.GRAVACAO.NOTA', { hora: props.hora })
  );

const irParaAChave = () => {
  const { link, rota } = destinoDaChave(resumo.value, props.conversationId);
  if (link) window.open(link, '_blank', 'noopener');
  else router.push(rota);
};

const ouvirDe = segundos => {
  player.value?.$el?.scrollIntoView?.({ block: 'nearest' });
  player.value?.ouvirDe(segundos);
};

// "Carlos:" e "Bia:", os mesmos nomes da ligação ao vivo. "Cliente:" e "Atendente:" só quando o nome não chega.
const nomeDoCliente = computed(() =>
  nomeNaFala(conversa.value?.meta?.sender?.name)
);
const nomeDeQuemAtendeu = computed(() => nomeNaFala(props.quemAtendeu));
const quemFalou = fala => {
  if (fala.lado === 'cliente')
    return nomeDoCliente.value
      ? `${nomeDoCliente.value}:`
      : t('LIGACAO_NO_PAINEL.GRAVACAO.CLIENTE');
  return nomeDeQuemAtendeu.value
    ? `${nomeDeQuemAtendeu.value}:`
    : t('LIGACAO_NO_PAINEL.GRAVACAO.ATENDENTE');
};

const TEXTO = 'text-[14px] leading-[20px] text-[#0A0A0A] dark:text-[#FAFAFA]';
const APOIO = 'text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]';
const VERDE = 'text-[#008069] dark:text-[#21C063]';
const FALAS_LONGAS = 8;
const corDeQuemFalou = fala =>
  fala.lado === 'cliente' ? 'text-[#0A0A0A] dark:text-[#FAFAFA]' : VERDE;
</script>

<template>
  <div
    class="flex flex-col gap-3 pt-3 mt-2 border-t border-[#0A0A0A]/[0.08] dark:border-white/10"
    data-gravacao-da-ligacao
  >
    <!-- Sem áudio ainda (ou nunca) -->
    <div v-if="!estado.guardada" class="flex flex-col gap-3">
      <div class="flex items-start gap-2.5" role="status">
        <Icon
          :icon="
            estado.estado === 'nao_gravada'
              ? 'i-lucide-file-x-2'
              : 'i-lucide-audio-lines'
          "
          class="size-5 shrink-0 text-[#3B3B3B] dark:text-[#D1D1D1]"
        />
        <div class="min-w-0">
          <p class="m-0 font-medium" :class="TEXTO">
            {{
              t(TITULOS_SEM_AUDIO[estado.estado] || TITULOS_SEM_AUDIO.a_caminho)
            }}
          </p>
          <p
            v-if="estado.estado !== 'a_caminho'"
            class="m-0 mt-0.5"
            :class="APOIO"
          >
            {{ textoSemAudio }}
          </p>
        </div>
      </div>
      <Button
        v-if="estado.estado !== 'a_caminho'"
        :label="
          comResumoDasFalas
            ? t('LIGACAO_NO_PAINEL.CONVERSA.ACRESCENTAR_ANOTACAO')
            : t('LIGACAO_NO_PAINEL.GRAVACAO.ANOTAR')
        "
        icon="i-lucide-notebook-pen"
        size="sm"
        :variant="
          estado.estado === 'atrasada' || comResumoDasFalas
            ? 'outline'
            : 'solid'
        "
        :color="
          estado.estado === 'atrasada' || comResumoDasFalas ? 'slate' : 'blue'
        "
        class="!h-11 self-start ms-[30px]"
        data-anotar
        @click="anotar"
      />
    </div>

    <template v-else>
      <!-- 1. O resumo -->
      <div v-if="resumo === 'pronto'" class="flex flex-col gap-1.5" data-resumo>
        <div
          class="flex items-center gap-1.5 text-[13px] font-medium"
          :class="VERDE"
        >
          <Icon icon="i-lucide-sparkles" class="size-4" />
          {{ t('LIGACAO_NO_PAINEL.GRAVACAO.RESUMO_TITULO') }}
        </div>
        <ul
          class="m-0 ps-5 flex flex-col gap-1 list-disc marker:text-[#8696A0]"
          :class="TEXTO"
        >
          <li v-for="ponto in pontos" :key="ponto.rotulo">
            <b class="font-medium me-1">{{ ponto.rotulo }}</b>
            <span>{{ ponto.texto }}</span>
          </li>
        </ul>
      </div>
      <p
        v-else-if="resumo === 'fazendo'"
        class="m-0 flex items-start gap-1.5"
        :class="APOIO"
        role="status"
      >
        <Icon
          icon="i-lucide-sparkles"
          class="size-4 shrink-0 mt-px"
          :class="VERDE"
        />
        <span>{{ t('LIGACAO_NO_PAINEL.GRAVACAO.FAZENDO') }}</span>
      </p>
      <p
        v-else-if="resumo === 'nao_deu' || resumo === 'sem_resumo'"
        class="m-0 flex items-start gap-1.5"
        :class="APOIO"
        role="status"
      >
        <Icon
          icon="i-lucide-sparkles"
          class="size-4 shrink-0 mt-px"
          :class="VERDE"
        />
        <span>
          <template v-if="pedidoFalhou">
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_FALHOU') }}
          </template>
          <template v-else-if="resumo === 'sem_resumo'">
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.SEM_RESUMO') }}
          </template>
          <template v-else>
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.NAO_DEU') }}
          </template>
          <button
            type="button"
            class="inline-flex items-center min-h-11 -my-3 ms-1 px-0 bg-transparent text-[14px] font-medium"
            :class="VERDE"
            :disabled="pedindo"
            data-tentar-de-novo
            @click="tentarDeNovo"
          >
            {{
              resumo === 'sem_resumo'
                ? t('LIGACAO_NO_PAINEL.GRAVACAO.RESUMIR')
                : t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_DE_NOVO')
            }}
          </button>
        </span>
      </p>

      <!-- 2. Um toque para ouvir, e o Baixar ao lado -->
      <div class="flex items-center gap-1 -mx-1">
        <div class="min-w-0 flex-1">
          <AudioDoWhatsapp ref="player" :attachment="anexo" sem-foto />
        </div>
        <a
          v-if="linkParaBaixar"
          :href="linkParaBaixar"
          download
          class="grid place-content-center size-11 shrink-0 rounded-full text-[#3B3B3B] dark:text-[#D1D1D1] hover:bg-[#0A0A0A]/[0.06] dark:hover:bg-white/10"
          :title="t('LIGACAO_NO_PAINEL.GRAVACAO.BAIXAR')"
          :aria-label="t('LIGACAO_NO_PAINEL.GRAVACAO.BAIXAR')"
          data-baixar-gravacao
        >
          <Icon icon="i-lucide-download" class="size-5" />
        </a>
      </div>
      <a
        v-if="linkDoCusto"
        :href="linkDoCusto"
        class="self-start inline-flex items-center gap-1 min-h-11 -my-2 text-[14px] font-medium hover:underline"
        :class="VERDE"
        data-ver-custo
      >
        <Icon icon="i-lucide-receipt" class="size-4" />
        {{ t('LIGACAO_NO_PAINEL.GRAVACAO.VER_CUSTO') }}
      </a>
      <template v-if="estado.estado === 'parcial'">
        <p class="m-0 -mt-1" :class="APOIO">{{ parouEm }}</p>
        <Button
          :label="t('LIGACAO_NO_PAINEL.GRAVACAO.ANOTAR')"
          icon="i-lucide-notebook-pen"
          size="sm"
          variant="outline"
          color="slate"
          class="!h-11 self-start"
          data-anotar
          @click="anotar"
        />
      </template>

      <!-- 3. O que foi dito, recolhido (uma rolagem só: a da conversa) -->
      <template v-if="resumo === 'pronto' && estado.falas.length">
        <button
          type="button"
          class="self-start flex items-center gap-1 min-h-11 -my-2 px-0 text-[14px] font-medium bg-transparent"
          :class="VERDE"
          :aria-expanded="aberta"
          data-ver-falas
          @click="aberta = !aberta"
        >
          {{
            aberta
              ? t('LIGACAO_NO_PAINEL.GRAVACAO.ESCONDER_FALAS')
              : t('LIGACAO_NO_PAINEL.GRAVACAO.VER_FALAS')
          }}
          <Icon
            :icon="aberta ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
            class="size-4"
          />
        </button>
        <ol
          v-if="aberta"
          class="m-0 p-0 list-none flex flex-col gap-1"
          data-falas
        >
          <li
            v-for="(fala, indice) in estado.falas"
            :key="indice"
            class="flex items-start gap-1.5 text-[14px] leading-[20px]"
          >
            <button
              type="button"
              class="shrink-0 flex items-center gap-1 min-h-11 -my-3 w-14 px-0 tabular-nums text-[12px] bg-transparent"
              :class="VERDE"
              :aria-label="
                t('LIGACAO_NO_PAINEL.GRAVACAO.OUVIR_DE', {
                  tempo: tempoDaFala(fala.t),
                })
              "
              @click="ouvirDe(fala.t)"
            >
              <Icon icon="i-lucide-play" class="size-3" />{{
                tempoDaFala(fala.t)
              }}
            </button>
            <span class="min-w-0 py-0.5">
              <b class="font-medium me-1" :class="corDeQuemFalou(fala)">{{
                quemFalou(fala)
              }}</b>
              <span class="text-[#3B3B3B] dark:text-[#D1D1D1]">{{
                fala.texto
              }}</span>
            </span>
          </li>
        </ol>
        <!-- O segundo "Esconder" só em conversa longa, quando o primeiro já saiu da tela. -->
        <button
          v-if="aberta && estado.falas.length > FALAS_LONGAS"
          type="button"
          class="self-start flex items-center gap-1 min-h-11 -my-2 px-0 text-[14px] font-medium bg-transparent"
          :class="VERDE"
          :aria-expanded="aberta"
          @click="aberta = false"
        >
          {{ t('LIGACAO_NO_PAINEL.GRAVACAO.ESCONDER_FALAS') }}
          <Icon icon="i-lucide-chevron-up" class="size-4" />
        </button>
      </template>

      <!-- Sem resumo por causa da chave -->
      <template v-if="problemaDaChave">
        <div
          v-if="resolveAChave"
          class="flex flex-col gap-3 p-3 rounded-lg bg-[#F0F2F5] dark:bg-white/[0.06]"
          data-chave-admin
        >
          <div class="flex items-start gap-2.5">
            <Icon
              :icon="CHAVE[resumo].icone"
              class="size-5 shrink-0"
              :class="VERDE"
            />
            <div class="min-w-0">
              <p class="m-0 font-medium" :class="TEXTO">
                {{ t(CHAVE[resumo].titulo) }}
              </p>
              <p class="m-0 mt-0.5" :class="APOIO">
                {{ t(CHAVE[resumo].texto) }}
              </p>
            </div>
          </div>
          <div class="flex flex-wrap gap-2 ms-[30px]">
            <Button
              :label="t(CHAVE[resumo].botao)"
              :icon="CHAVE[resumo].iconeDoBotao"
              size="sm"
              class="!h-11"
              data-ir-para-a-chave
              @click="irParaAChave"
            />
            <Button
              v-if="resumo === 'sem_credito'"
              :label="t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_AGORA')"
              variant="outline"
              color="slate"
              size="sm"
              class="!h-11 !bg-n-solid-1 !text-n-slate-12"
              :is-loading="pedindo"
              data-tentar-agora
              @click="tentarDeNovo"
            />
          </div>
          <p
            v-if="pedidoFalhou"
            class="m-0 ms-[30px]"
            :class="APOIO"
            role="status"
          >
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_FALHOU') }}
          </p>
        </div>
        <p
          v-else
          class="m-0 flex items-start gap-1.5"
          :class="APOIO"
          data-chave-atendente
        >
          <Icon
            icon="i-lucide-sparkles"
            class="size-4 shrink-0 mt-px text-[#8696A0]"
          />
          <span>
            {{
              resumo === 'sem_chave'
                ? t('LIGACAO_NO_PAINEL.GRAVACAO.ATENDENTE_SEM_CHAVE', {
                    nome: quemAdministra,
                  })
                : t('LIGACAO_NO_PAINEL.GRAVACAO.ATENDENTE_PROBLEMA', {
                    nome: quemAdministra,
                  })
            }}
          </span>
        </p>
      </template>
    </template>
  </div>
</template>
