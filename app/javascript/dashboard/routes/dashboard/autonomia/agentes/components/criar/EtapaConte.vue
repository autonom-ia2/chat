<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import AgenteErro from '../AgenteErro.vue';
import CompositorAA from '../CompositorAA.vue';
import RespostasRapidas from '../RespostasRapidas.vue';
import MaterialDaConversa from './MaterialDaConversa.vue';
import { COBRANCA_DA_OPENAI } from '../../utils/motivoDaFonte';
import { usePodeColocarCredito } from '../../composables/usePodeColocarCredito';

// #1181 PR2 (protótipo T03) — a conversa com o Construtor, à esquerda (no celular, a tela inteira,
// com o campo fixo embaixo). A IA fala primeiro. #3547: cada pergunta vem com as respostas prontas que o
// próprio Construtor escreveu (`opcoes`); tocar numa envia na hora, como botão de resposta do WhatsApp. As
// "ideias" do agente de ramo (#2881) preenchem o campo. Clipe opcional para arquivo ou foto; nada é
// obrigatório. Falha vira cartão no lugar da resposta, com "Tentar de novo".
// Recebe o estado pronto (useConversaDeCriacao na página) e só emite o que a pessoa fez. O texto do
// campo é `v-model:rascunho`: a página o preenche ("Respondeu errado?") e o devolve quando o turno
// não entra (409).
const props = defineProps({
  falas: { type: Array, required: true },
  estadoDoMaterial: { type: Function, required: true },
  // #3532 — o material como o servidor o vê (motivo, nova leitura, o que faltou) e o nome que os balões usam.
  fonteDoMaterial: { type: Function, default: () => null },
  nomeDoAgente: { type: String, default: '' },
  pensando: { type: Boolean, default: false },
  demorando: { type: Boolean, default: false },
  falhou: { type: Boolean, default: false },
  // #3202 — a falha foi a chave da OpenAI da conta sem crédito: o cartão diz isso e leva à cobrança da OpenAI.
  semCredito: { type: Boolean, default: false },
  aviso: { type: String, default: null },
  // #2489 — { nome } do arquivo que não subiu enquanto o turno esperava, ou null.
  falhaAoSubir: { type: Object, default: null },
  fechada: { type: Boolean, default: false },
  respostas: { type: Number, default: 0 },
  ideias: { type: Array, default: () => [] },
  // #3547 — as respostas prontas da pergunta da vez, do Construtor. Sem elas, só o campo.
  opcoes: { type: Array, default: () => [] },
  exemploDoCampo: { type: String, default: '' },
  // #2881 — agente pronto por ramo: a conversa tem duas perguntas, e as ideias e o exemplo do campo acompanham cada
  // uma (a página troca os textos), não só a primeira.
  ideiasEmTodaPergunta: { type: Boolean, default: false },
  // No celular a etapa é a tela inteira e o campo fica fixo embaixo, com a barra do slot `barra`.
  celular: { type: Boolean, default: false },
  // Copiloto da equipe (#1494): a introdução fala de ajudar a equipe, não de atender.
  interno: { type: Boolean, default: false },
  // Tema 14 (#1434): o ajudante fala de ajudar outros agentes.
  ajudante: { type: Boolean, default: false },
});

// `trocar` (arquivo, material): "Mandar arquivo" no balão de um material com problema; o novo entra no lugar dele.
const emit = defineEmits(['enviar', 'tentarDeNovo', 'tirar', 'trocar']);

const { t } = useI18n();
// #3532 — o link da cobrança só para quem cuida da chave; os outros avisam o administrador (o mesmo critério do balão).
const podeColocarCredito = usePodeColocarCredito();
const NS = 'AGENTS.JORNADA.CRIAR.CONTE';

const intro = computed(() => {
  if (props.ajudante) return t(`${NS}.INTRO_AJUDANTE`);
  return props.interno ? t(`${NS}.INTRO_COPILOTO`) : t(`${NS}.INTRO`);
});

const rascunho = defineModel('rascunho', { type: String, default: '' });
const compositor = ref(null);
const rolagem = ref(null);

const offline = computed(
  () =>
    props.falhou &&
    typeof navigator !== 'undefined' &&
    navigator.onLine === false
);
// #1369 — ideias e opções respondem à pergunta do Construtor: só com ela aberta, a última fala da conversa,
// sem "Pensando…" e sem falha (#3547: senão a pessoa responderia a pergunta anterior debaixo do erro). Arquivo
// mandado sem texto não é resposta (não sai turno): a pergunta continua aberta.
const perguntaAberta = computed(
  () =>
    !props.pensando &&
    !props.falhou &&
    !props.fechada &&
    props.falas.filter(fala => fala.de !== 'material').at(-1)?.de ===
      'assistente'
);
const noComeco = computed(
  () => props.respostas === 0 || props.ideiasEmTodaPergunta
);
const mostrarIdeias = computed(
  () => props.ideias.length > 0 && noComeco.value && perguntaAberta.value
);
const mostrarOpcoes = computed(
  () => props.opcoes.length > 0 && perguntaAberta.value
);
// #3547 — o convite do clipe aparece uma vez, logo depois da primeira resposta, e some quando algo foi mandado.
const mostrarLinhaDoAnexo = computed(
  () =>
    props.respostas === 1 &&
    !props.fechada &&
    !props.falas.some(fala => fala.de === 'material')
);
const silencioso = computed(() => props.fechada && !props.celular);
const placeholder = computed(() =>
  noComeco.value && props.exemploDoCampo
    ? props.exemploDoCampo
    : t('AGENTS.JORNADA.COMPOSITOR.ESCREVA')
);

const usarIdeia = async ideia => {
  rascunho.value = ideia;
  await nextTick();
  compositor.value?.focar();
};

const enviar = carga => {
  emit('enviar', carga);
  rascunho.value = '';
};

// A resposta pronta vai como a fala da pessoa; o que ela já tinha escrito fica no campo, e o foco volta a ele.
const responderComOpcao = async opcao => {
  emit('enviar', { texto: opcao, anexos: [] });
  // No celular, focar o campo abre o teclado em quem tocou justamente para não digitar.
  if (props.celular) return;
  await nextTick();
  compositor.value?.focar();
};

const abrirArquivos = () => compositor.value?.abrirArquivos();

// #3532 — "Mandar arquivo" no balão de um arquivo ou site com problema troca o material, como na caixa da base. A foto
// segue pelo clipe da conversa (ela não vai para a base).
const seletorDaTroca = ref(null);
const trocando = ref(null);
const mandarOutro = material => {
  if (material.tipo === 'foto') {
    abrirArquivos();
    return;
  }
  trocando.value = material;
  seletorDaTroca.value?.click();
};
const aoEscolherATroca = evento => {
  const [arquivo] = evento.target.files || [];
  evento.target.value = '';
  if (arquivo) emit('trocar', arquivo, trocando.value);
  trocando.value = null;
};

// A conversa acompanha o fim a cada fala nova.
watch(
  () => [props.falas.length, props.pensando, props.falhou],
  async () => {
    await nextTick();
    const caixa = rolagem.value;
    if (caixa) caixa.scrollTop = caixa.scrollHeight;
  }
);

defineExpose({ abrirArquivos, focar: () => compositor.value?.focar() });
</script>

<template>
  <section
    :aria-label="t(`${NS}.ROTULO`)"
    class="flex flex-col min-w-0 min-h-0"
    :class="
      celular
        ? 'pb-64'
        : 'h-full overflow-hidden rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6'
    "
  >
    <div
      ref="rolagem"
      class="flex flex-col flex-1 min-h-0 gap-3"
      :class="celular ? '' : 'p-5 overflow-y-auto'"
    >
      <p
        class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-blue-2 text-n-slate-12"
      >
        <span class="i-lucide-info size-4 mt-0.5 shrink-0" aria-hidden="true" />
        <span data-intro>
          {{ intro }}
        </span>
      </p>
      <div
        data-conversa
        role="log"
        aria-live="polite"
        :aria-label="t(`${NS}.CONVERSA`)"
        class="flex flex-col gap-3"
      >
        <template v-for="fala in falas" :key="fala.chave">
          <MaterialDaConversa
            v-if="fala.de === 'material'"
            :material="fala.material"
            :estado="estadoDoMaterial(fala.material)"
            :fonte="fonteDoMaterial(fala.material)"
            :nome-agente="nomeDoAgente"
            @mandar-outro="mandarOutro(fala.material)"
            @tirar="emit('tirar', $event)"
            @contar="compositor?.focar()"
          />
          <div
            v-else
            :data-fala="fala.de"
            class="flex items-end gap-2"
            :class="fala.de === 'voce' ? 'justify-end' : ''"
          >
            <span
              v-if="fala.de === 'assistente'"
              aria-hidden="true"
              class="grid rounded-full place-items-center size-8 shrink-0 bg-n-iris-3 text-n-iris-11"
            >
              <span class="i-lucide-sparkles size-4" />
            </span>
            <p
              class="relative px-4 py-2.5 m-0 text-base leading-relaxed whitespace-pre-line rounded-2xl max-w-[85%] text-n-slate-12"
              :class="
                fala.de === 'voce'
                  ? 'bg-n-blue-3 rounded-ee-md'
                  : 'bg-n-slate-2 rounded-es-md'
              "
            >
              <span class="sr-only">{{
                fala.de === 'voce' ? t(`${NS}.VOCE`) : t(`${NS}.ASSISTENTE`)
              }}</span>
              {{ fala.texto }}
            </p>
          </div>
        </template>
        <div
          v-if="pensando"
          data-pensando
          class="flex items-center gap-2 text-sm text-n-slate-11"
        >
          <span
            aria-hidden="true"
            class="grid rounded-full place-items-center size-8 shrink-0 bg-n-iris-3 text-n-iris-11"
          >
            <span class="i-lucide-sparkles size-4" />
          </span>
          <span class="flex gap-1" aria-hidden="true">
            <span
              v-for="ponto in 3"
              :key="ponto"
              class="rounded-full size-1.5 bg-n-slate-9 motion-safe:animate-pulse"
            />
          </span>
          <span>{{ t(`${NS}.PENSANDO`) }}</span>
        </div>
        <p
          v-if="pensando && demorando"
          role="status"
          data-demorando
          class="m-0 text-sm text-n-slate-11"
        >
          {{ t(`${NS}.DEMORANDO`) }}
        </p>
        <AgenteErro
          v-if="falhou && !pensando && semCredito && !offline"
          data-erro-conversa
          data-sem-credito
          :titulo="t(`${NS}.SEM_CREDITO`)"
          :garantia="
            podeColocarCredito
              ? t(`${NS}.SEM_CREDITO_GARANTIA`)
              : t(`${NS}.SEM_CREDITO_GARANTIA_AVISAR`)
          "
          :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
          @acao="emit('tentarDeNovo')"
        >
          <a
            v-if="podeColocarCredito"
            :href="COBRANCA_DA_OPENAI"
            target="_blank"
            rel="noopener noreferrer"
            data-link-credito
            class="inline-flex items-center gap-1 text-sm font-medium text-n-blue-11 underline min-h-11"
          >
            {{ t(`${NS}.SEM_CREDITO_LINK`) }}
            <span aria-hidden="true" class="i-lucide-external-link size-4" />
          </a>
        </AgenteErro>
        <AgenteErro
          v-else-if="falhou && !pensando"
          data-erro-conversa
          :tom="offline ? 'ambar' : 'rubi'"
          :titulo="offline ? t('AGENTS.JORNADA.ERRO.OFFLINE') : t(`${NS}.ERRO`)"
          :garantia="t(`${NS}.ERRO_GARANTIA`)"
          :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
          @acao="emit('tentarDeNovo')"
        />
      </div>
      <RespostasRapidas
        v-if="mostrarIdeias"
        data-ideias
        :rotulo="t('AGENTS.JORNADA.COMUM.IDEIAS')"
        :opcoes="ideias"
        @escolher="usarIdeia"
      />
      <RespostasRapidas
        v-if="mostrarOpcoes"
        data-opcoes
        class="ps-10"
        :empilhar="celular"
        :rotulo="t('AGENTS.JORNADA.COMUM.RESPOSTAS_PRONTAS')"
        :opcoes="opcoes"
        @escolher="responderComOpcao"
      />
      <p
        v-if="mostrarLinhaDoAnexo"
        data-linha-anexo
        class="flex items-start gap-1.5 m-0 text-sm text-n-slate-11"
      >
        <span
          class="i-lucide-paperclip size-4 mt-0.5 shrink-0"
          aria-hidden="true"
        />
        <I18nT :keypath="`${NS}.ANEXO_FRASE`" tag="span" scope="global">
          <template #acao>
            <button
              type="button"
              data-mande-aqui
              class="py-3 -my-3 font-semibold underline text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              @click="abrirArquivos"
            >
              {{ t(`${NS}.ANEXO_ACAO`) }}
            </button>
          </template>
        </I18nT>
      </p>
    </div>
    <div
      class="flex flex-col gap-2"
      :class="
        celular
          ? 'fixed inset-x-0 bottom-0 z-20 py-4 pe-4 ps-20 border-t bg-n-solid-1 border-n-weak'
          : 'p-4 border-t border-n-weak'
      "
    >
      <slot name="barra" />
      <p v-if="silencioso" class="px-1 m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.MAIS`) }}
      </p>
      <input
        ref="seletorDaTroca"
        data-seletor-da-troca
        type="file"
        class="hidden"
        @change="aoEscolherATroca"
      />
      <CompositorAA
        ref="compositor"
        v-model="rascunho"
        anexar
        :placeholder="placeholder"
        :enviando="pensando"
        @enviar="enviar"
      />
      <p
        v-if="falhaAoSubir"
        data-falha-ao-subir
        role="alert"
        class="px-1 m-0 text-sm text-n-ruby-11"
      >
        {{ t(`${NS}.NAO_SUBIU`, { nome: falhaAoSubir.nome }) }}
      </p>
      <p
        v-if="pensando || aviso === 'espere'"
        data-espere
        role="status"
        class="px-1 m-0 text-sm text-n-slate-11"
      >
        {{ t(`${NS}.ESPERE`) }}
      </p>
    </div>
  </section>
</template>
