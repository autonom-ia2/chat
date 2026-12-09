<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import {
  estadoDasLigacoes,
  fraseDaRegra,
  useCaminhosDasLigacoes,
} from '../../composables/useLigacoesDoAgente';

// #3530 — a linha "Ligações" no resumo da página do agente, com o mesmo desenho das outras linhas: ícone, título, a
// frase do estado real e um botão. Cada estado leva a um caminho: sem canal, escolher onde atende; canal que não é
// WhatsApp, pôr o agente também num WhatsApp; WhatsApp sem ligações, abrir os ajustes da caixa; sem a chave da conta,
// colocá-la (só o administrador; a equipe lê quem resolve). "Fazer ligações" só aparece com a etapa 5 (#3524).
const props = defineProps({
  ligacoes: { type: Object, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
});

const emit = defineEmits(['alterar', 'abrir', 'escolherCanal']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES';
const tituloId = `ligacoes-${useId()}`;
const { podeColocarChave, podeConectarCanal } = usePermissoesDaJornada();
const { colocarChave, abrirCaixa } = useCaminhosDasLigacoes();

const estado = computed(() => estadoDasLigacoes(props.ligacoes));
const canal = computed(() => props.ligacoes.canal?.nome || '');
const comRegra = computed(() =>
  ['ligado', 'sem_chave', 'agente_desligado'].includes(estado.value)
);
// Por que não está atendendo, na própria linha (quem chega rolando não liga à faixa do topo).
const textoParado = computed(() =>
  estado.value === 'agente_desligado'
    ? t(`${NS}.AGENTE_DESLIGADO`, { nome: props.nome })
    : t(`${NS}.PARADO`, { nome: props.nome })
);
const regra = computed(() => {
  const frase = fraseDaRegra(t, NS, props.ligacoes);
  const voz = props.ligacoes.voz;
  if (!voz) return frase;
  return `${frase} ${t(`${NS}.VOZ_${voz === 'masculina' ? 'MASCULINA' : 'FEMININA'}`)}`;
});
const BOTAO =
  'max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0';
</script>

<template>
  <div
    data-linha="ligacoes"
    :data-estado="estado"
    role="group"
    :aria-labelledby="tituloId"
    class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
  >
    <div class="flex items-start flex-1 min-w-0 gap-3">
      <span
        class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
        aria-hidden="true"
      >
        <span class="i-lucide-phone size-5 text-n-slate-11" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h3 :id="tituloId" class="m-0 text-sm font-semibold text-n-slate-11">
          {{ t(`${NS}.TITULO`) }}
        </h3>

        <template v-if="estado === 'sem_canal'">
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.CANAL.SEM_CANAL`, { nome }) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.CANAL.SEM_CANAL_TEXTO`, { nome }) }}
          </p>
        </template>

        <template v-else-if="estado === 'canal_sem_ligacao'">
          <template v-if="ligacoes.canal.whatsapp">
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.WHATSAPP_DESLIGADO`, { canal }) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(
                  `${NS}.CANAL.${podeConectarCanal ? 'WHATSAPP_DESLIGADO_TEXTO' : 'WHATSAPP_DESLIGADO_EQUIPE'}`,
                  { nome }
                )
              }}
            </p>
          </template>
          <template v-else>
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.SEM_LIGACAO`, { canal }) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{ t(`${NS}.CANAL.SEM_LIGACAO_TEXTO`, { nome }) }}
            </p>
          </template>
        </template>

        <template v-else-if="estado === 'desligado'">
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.DESLIGADO`, { nome }) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.DESLIGADO_TEXTO`, { nome }) }}
          </p>
        </template>

        <p
          v-else-if="estado === 'nao_atende'"
          class="m-0 text-sm text-n-slate-12"
        >
          {{ t(`${NS}.NAO_ATENDE`, { nome }) }}
        </p>

        <template v-else-if="comRegra">
          <p v-if="estado === 'ligado'" class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.LIGADO`, { nome, canal }) }}
          </p>
          <p
            v-else
            class="flex items-start gap-1.5 m-0 text-sm font-medium"
            :class="
              estado === 'agente_desligado'
                ? 'text-n-amber-11'
                : 'text-n-ruby-11'
            "
          >
            <span
              class="i-lucide-phone-off size-4 mt-0.5 shrink-0"
              aria-hidden="true"
            />
            {{ textoParado }}
          </p>
          <p data-regra class="m-0 text-sm text-n-slate-11">{{ regra }}</p>

          <div
            v-if="estado === 'sem_chave'"
            data-aviso-chave
            class="flex flex-col gap-1 p-3 mt-2 max-sm:-ms-12 text-sm rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
          >
            <p class="flex items-start gap-1.5 m-0 font-medium">
              <span
                class="i-lucide-key-round size-4 mt-0.5 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{
                t(
                  `${NS}.SEM_CHAVE.${podeColocarChave ? 'TITULO_ADMIN' : 'TITULO_EQUIPE'}`
                )
              }}
            </p>
            <p class="m-0 text-n-slate-11 ps-[22px]">
              {{
                t(
                  `${NS}.SEM_CHAVE.${podeColocarChave ? 'TEXTO_ADMIN' : 'TEXTO_EQUIPE'}`,
                  { nome }
                )
              }}
            </p>
          </div>
        </template>
      </div>
    </div>

    <template v-if="podeGerenciar">
      <AgenteBotao
        v-if="estado === 'sem_canal'"
        data-escolher-canal
        :class="BOTAO"
        variante="contorno"
        @click="emit('escolherCanal')"
      >
        {{ t(`${NS}.CANAL.POR_NUM_WHATSAPP`, { nome }) }}
      </AgenteBotao>
      <template v-else-if="estado === 'canal_sem_ligacao'">
        <AgenteBotao
          v-if="ligacoes.canal.whatsapp && podeConectarCanal"
          data-abrir-caixa
          :class="BOTAO"
          variante="contorno"
          @click="abrirCaixa(ligacoes.canal.id, nome)"
        >
          {{ t(`${NS}.CANAL.ABRIR_CAIXA`) }}
        </AgenteBotao>
        <AgenteBotao
          v-else-if="!ligacoes.canal.whatsapp"
          data-por-no-whatsapp
          :class="BOTAO"
          variante="contorno"
          @click="emit('abrir', 'onde')"
        >
          {{ t(`${NS}.CANAL.POR_NUM_WHATSAPP`, { nome }) }}
        </AgenteBotao>
      </template>
      <AgenteBotao
        v-else-if="estado === 'desligado'"
        data-ativar
        :class="BOTAO"
        variante="contorno"
        @click="emit('alterar')"
      >
        {{ t(`${NS}.ATIVAR`) }}
      </AgenteBotao>
      <div
        v-else-if="estado === 'sem_chave' && podeColocarChave"
        class="flex flex-col items-end gap-2 shrink-0 max-sm:w-full max-sm:items-stretch"
      >
        <AgenteBotao
          data-colocar-chave
          class="max-sm:w-full"
          icone="i-lucide-key-round"
          @click="colocarChave(nome)"
        >
          {{ t(`${NS}.SEM_CHAVE.COLOCAR`) }}
        </AgenteBotao>
        <AgenteBotao
          data-alterar="ligacoes"
          :class="BOTAO"
          variante="fantasma"
          :aria-label="t(`${NS}.ALTERAR_ARIA`)"
          @click="emit('alterar')"
        >
          {{ t('AGENTS.JORNADA.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </div>
      <AgenteBotao
        v-else
        data-alterar="ligacoes"
        :class="BOTAO"
        variante="fantasma"
        :aria-label="t(`${NS}.ALTERAR_ARIA`)"
        @click="emit('alterar')"
      >
        {{ t('AGENTS.JORNADA.PAGINA.ALTERAR') }}
      </AgenteBotao>
    </template>
  </div>
</template>
