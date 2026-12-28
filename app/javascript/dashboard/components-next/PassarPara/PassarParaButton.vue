<script setup>
// #1593 — "Passar para…" na conversa: quem atende escolhe quem assume, entre as pessoas da caixa e os agentes de IA
// que podem receber nela (regra dos Agentes, com a Fase 2). Uma frase confirma o que vai acontecer; a recusa do
// servidor aparece em linguagem simples. Só nas contas com a Fase 2 dos Agentes ligada (o piloto).
// Com um agente de IA na conversa, o selo diz com quem ela está e quem passou (a origem, do registro de passagens do
// CRM), e o topo da lista oferece "Devolver para …". O servidor só é consultado quando a pessoa abre o botão.
// #2882 — o robô de outro sistema ligado à caixa (n8n…) entra na mesma lista dos agentes de IA: para quem atende, ele é
// a IA da caixa, e escolhê-lo devolve a conversa a ele.
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useEventListener, useResizeObserver } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Avatar from 'next/avatar/Avatar.vue';
import PassarParaAPI from 'dashboard/api/passarPara';
import { useFase2 } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useFase2';

const props = defineProps({
  conversation: { type: Object, required: true },
  // Topo estreito no computador (painel do contato aberto): o mesmo desenho do celular.
  compacto: { type: Boolean, default: false },
  // Falta espaço para o texto inteiro do selo: ele fica no `title`.
  seloCurto: { type: Boolean, default: false },
});

const { t } = useI18n();
const store = useStore();
const fase2 = useFase2();
const P = 'CRM_KANBAN.PASSAR_PARA';
const PREFIXO_IA = 'ia:';
const PREFIXO_ROBO = 'robo:';
const DEVOLVER = 'devolver';
// Códigos que o servidor devolve e a tela explica (Crm::PassarPara e Autonomia::Agents::PassarParaIa).
const RECUSAS = [
  'fase2_desligada',
  'nao_atende_cliente',
  'sem_vinculo_na_caixa',
  'outra_conta',
  'conversa_resolvida',
  'pessoa_atribuida',
  'pessoa_fora_da_caixa',
  'destino_invalido',
  'robo_fora_da_caixa',
];

const dialogRef = ref(null);
const carregando = ref(false);
const passando = ref(false);
// O que o servidor diz da conversa: { fase2, sem_robo, pessoas, agentes, robos, com_ia, origem }.
const retrato = ref(null);
const escolhido = ref('');
const recusa = ref('');
// Sem a resposta do servidor não há lista: a tela diz e oferece tentar de novo.
const falhouAoLer = ref(false);
// Cada abertura da janela tem o seu número: a releitura que chega atrasada, de outra abertura ou conversa, não mexe no foco.
let abertura = 0;

const primeiroNome = nome => String(nome || '').split(' ')[0];
const conversaId = computed(() => props.conversation.id);
const eu = computed(() => store.getters.getCurrentUser);
const atribuida = computed(() => props.conversation.meta?.assignee || null);
const comRobo = computed(
  () => props.conversation.meta?.assignee_type === 'AgentBot'
);
const souEu = computed(
  () => !comRobo.value && atribuida.value?.id === eu.value?.id
);

// Sem resposta (ou sem a lista de pessoas, o contrato de agora): com um retrato já na tela, ele fica (o selo e a recusa
// continuam visíveis); sem nenhum, a tela diz que não deu.
const lerRetrato = async () => {
  const pedido = conversaId.value;
  try {
    const { data } = await PassarParaAPI.quemPodeReceber(pedido);
    if (pedido !== conversaId.value) return;
    if (!Array.isArray(data?.pessoas)) throw new Error('sem pessoas');
    retrato.value = data;
    falhouAoLer.value = false;
  } catch {
    if (pedido === conversaId.value) falhouAoLer.value = !retrato.value;
  }
};

// O retrato (destinos, selo e origem) é da conversa em que o botão foi aberto: outra conversa começa sem ele.
watch(conversaId, () => {
  abertura += 1;
  retrato.value = null;
  falhouAoLer.value = false;
  carregando.value = false;
});
// O robô saiu da conversa: o selo sai junto.
watch(comRobo, comBot => {
  if (!comBot) retrato.value = null;
});

const comIa = computed(() => retrato.value?.com_ia || null);
const origem = computed(() => (comIa.value && retrato.value?.origem) || null);
const nomeDoAgente = computed(() => comIa.value?.name || '');
// O selo: com quem está e quem passou. Robô de outro sistema (n8n, Zapier…) aparece como "agente externo".
const selo = computed(() => {
  if (!comIa.value) return '';
  if (!origem.value) return t(`${P}.COM_IA`, { nome: comIa.value.name });
  const externo = origem.value.classe === 'AgentBot';
  return t(externo ? `${P}.COM_IA_POR_EXTERNO` : `${P}.COM_IA_POR`, {
    nome: comIa.value.name,
    por: externo ? origem.value.name : primeiroNome(origem.value.name),
  });
});
const devolver = computed(() =>
  origem.value?.pode_receber
    ? {
        valor: DEVOLVER,
        id: origem.value.id,
        nome: primeiroNome(origem.value.name),
        devolver: true,
      }
    : null
);
// #1140 (correção 5) — as pessoas vêm do servidor, já filtradas pela regra que ele usa para aceitar a passagem: a lista
// só oferece quem pode receber.
const pessoas = computed(() =>
  (retrato.value?.pessoas || [])
    .filter(pessoa => pessoa.id !== devolver.value?.id)
    .map(pessoa => ({
      valor: String(pessoa.id),
      id: pessoa.id,
      tipo: 'pessoa',
      nome: pessoa.name,
      foto: pessoa.thumbnail,
      status: pessoa.availability_status,
      comEla: !comRobo.value && atribuida.value?.id === pessoa.id,
      voce: pessoa.id === eu.value?.id,
    }))
);
const destinoDeIa = (prefixo, tipo) => item => ({
  valor: `${prefixo}${item.id}`,
  id: item.id,
  tipo,
  nome: item.name,
  comEla: item.com_a_conversa,
});
const daIa = computed(() => [
  ...(retrato.value?.agentes || []).map(destinoDeIa(PREFIXO_IA, 'ia')),
  ...(retrato.value?.robos || []).map(destinoDeIa(PREFIXO_ROBO, 'robo')),
]);
const todos = computed(() => [
  ...(devolver.value ? [devolver.value] : []),
  ...pessoas.value,
  ...daIa.value,
]);
const escolha = computed(
  () => todos.value.find(item => item.valor === escolhido.value) || null
);
const ninguem = computed(() => !todos.value.some(item => !item.comEla));
const confirmacao = computed(() => {
  const destino = escolha.value;
  if (!destino) return '';
  if (destino.devolver) {
    return t(`${P}.CONFIRMA_DEVOLVE`, {
      nome: destino.nome,
      agente: nomeDoAgente.value,
    });
  }
  if (souEu.value) return t(`${P}.CONFIRMA_SAI`, { nome: destino.nome });
  if (comIa.value) {
    return t(`${P}.CONFIRMA_NO_LUGAR`, {
      nome: destino.nome,
      agente: nomeDoAgente.value,
    });
  }
  return t(`${P}.CONFIRMA`, { nome: destino.nome });
});

// A lista rola por trás do rodapé preso. `escondidas`: quantas opções ainda estão abaixo dele, para a pessoa saber que há
// mais gente e não concluir que o colega não pode receber.
const listaRef = ref(null);
const rodapeRef = ref(null);
const escondidas = ref(0);
const FOLGA = 16;
const janela = () => rodapeRef.value?.closest('dialog');
const topoDoRodape = () => rodapeRef.value.getBoundingClientRect().top;
const opcoesEscondidas = () => {
  if (!listaRef.value || !rodapeRef.value) return [];
  const topo = topoDoRodape();
  return [...listaRef.value.querySelectorAll('label')].filter(opcao => {
    const { top, bottom } = opcao.getBoundingClientRect();
    return (top + bottom) / 2 > topo;
  });
};
const contarEscondidas = () => {
  escondidas.value = opcoesEscondidas().length;
};
const verMais = ({ detail }) => {
  const livre = opcoesEscondidas()
    .map(opcao => opcao.querySelector('input:not(:disabled)'))
    .find(Boolean);
  const altura = topoDoRodape() - janela().getBoundingClientRect().top;
  janela().scrollBy({
    top: altura - 3 * FOLGA,
    behavior: detail ? 'smooth' : 'auto',
  });
  // Acionado pelo teclado, o botão pode sumir no fim da lista: o foco segue para a primeira opção livre que estava
  // escondida.
  if (!detail) livre?.focus({ preventScroll: true });
};

// O rodapé cresce com a confirmação, e o foco do teclado pode cair atrás dele: rola só o que falta para a opção aparecer.
const mostrarOpcao = async ({ target }) => {
  await nextTick();
  const opcao = target.closest('label');
  if (!opcao || !rodapeRef.value) return;
  const { top, bottom } = opcao.getBoundingClientRect();
  const abaixo = bottom + FOLGA - topoDoRodape();
  const acima = top - FOLGA - (janela()?.getBoundingClientRect().top || 0);
  if (abaixo > 0) janela()?.scrollBy({ top: abaixo });
  else if (acima < 0) janela()?.scrollBy({ top: acima });
};
// O segundo clique de um clique duplo pode cair em outra pessoa, se a lista rolou no primeiro.
const semSegundoClique = evento => {
  if (evento.detail > 1) evento.preventDefault();
};
// Quem usa teclado ou leitor de tela começa na lista, e volta a ela depois de uma recusa.
const focarLista = async () => {
  await nextTick();
  listaRef.value
    ?.querySelector('input:not(:disabled)')
    ?.focus({ preventScroll: true });
  contarEscondidas();
};

const abrir = async () => {
  abertura += 1;
  escolhido.value = '';
  recusa.value = '';
  escondidas.value = 0;
  dialogRef.value?.open();
  carregando.value = true;
  const pedido = conversaId.value;
  try {
    await lerRetrato();
  } finally {
    // A resposta de outra conversa não tira o "carregando" desta.
    if (pedido === conversaId.value) {
      carregando.value = false;
      focarLista();
    }
  }
};

const textoDaRecusa = codigo => {
  const conhecido = RECUSAS.includes(codigo) ? codigo : 'erro';
  return t(`${P}.RECUSA.${conhecido.toUpperCase()}`, {
    nome: escolha.value?.nome || '',
  });
};

// Quem assumiu entra na conversa da lista na hora: a pessoa, o robô do agente de IA ou o robô de outro sistema (o
// cabeçalho e o selo mudam sem esperar o aviso do servidor).
const atualizarConversa = (conversationId, data, destino) => {
  if (destino.tipo === 'robo') {
    store.dispatch('setCurrentChatAssignee', {
      conversationId,
      assignee: { id: destino.id, name: destino.nome },
      assigneeType: 'AgentBot',
    });
  } else if (data.assignee) {
    store.dispatch('setCurrentChatAssignee', {
      conversationId,
      assignee: data.assignee,
    });
  } else if (data.com_ia) {
    store.dispatch('setCurrentChatAssignee', {
      conversationId,
      assignee: { id: data.com_ia.bot_id, name: data.com_ia.name },
      assigneeType: 'AgentBot',
    });
  }
};

// O scroll do <dialog> não sobe: ouvido na captura. A recusa de antes some quando a pessoa escolhe outro.
useEventListener(document, 'scroll', contarEscondidas, { capture: true });
// A janela mudou de tamanho: a opção com o foco não fica atrás do rodapé.
useEventListener(window, 'resize', () => {
  contarEscondidas();
  const comFoco = document.activeElement;
  if (listaRef.value?.contains(comFoco)) mostrarOpcao({ target: comFoco });
});
// O rodapé cobre mais opções quando cresce, inclusive com o próprio "Ver mais".
useResizeObserver(rodapeRef, contarEscondidas);
watch([escolhido, recusa, todos], async () => {
  if (escolhido.value) recusa.value = '';
  await nextTick();
  contarEscondidas();
});

const confirmar = async () => {
  const destino = escolha.value;
  // A pessoa pode trocar de conversa enquanto o pedido está em voo: a resposta vale só para a conversa pedida.
  const pedido = conversaId.value;
  const desta = abertura;
  passando.value = true;
  recusa.value = '';
  try {
    const { data } = await PassarParaAPI.passar(pedido, {
      tipo: destino.devolver ? 'pessoa' : destino.tipo,
      id: destino.id,
    });
    atualizarConversa(pedido, data, destino);
    if (pedido !== conversaId.value) return;
    retrato.value = data;
    // Passou para a IA mas o servidor ainda não mostra com quem está: lê de novo.
    if (destino.tipo === 'ia' && !data.com_ia) lerRetrato();
    dialogRef.value?.close();
    useAlert(t(`${P}.PRONTO`, { nome: destino.nome }));
  } catch (erro) {
    if (pedido !== conversaId.value) return;
    recusa.value = textoDaRecusa(erro?.response?.data?.codigo);
    escolhido.value = '';
    // A lista se atualiza: quem parou ou saiu da caixa deixa de aparecer. Quem já escolheu outro fica onde está.
    lerRetrato().then(() => {
      if (desta === abertura && !escolhido.value) focarLista();
    });
  } finally {
    passando.value = false;
  }
};
</script>

<template>
  <!-- Raiz sempre presente (vue/no-root-v-if): sem a Fase 2, nada aparece. -->
  <div class="contents">
    <!-- No computador, quem encolhe quando falta espaço é o assunto do funil (#4260). -->
    <div v-if="fase2" class="flex min-w-0 items-center gap-2 xl:shrink-0">
      <!-- No celular só cabe o essencial: o rosto de robô com o nome e o botão só com o ícone. -->
      <span
        v-if="comIa"
        data-com-ia
        :title="selo"
        class="inline-flex min-w-0 items-center gap-1.5 rounded-full bg-n-iris-3 px-2 py-1 text-xs font-medium text-n-iris-11"
        :class="compacto && 'xl:px-1'"
      >
        <span class="i-lucide-bot size-3.5 shrink-0" aria-hidden="true" />
        <span class="truncate" :class="compacto ? 'xl:sr-only' : 'sm:hidden'">
          {{ comIa.name }}
        </span>
        <span v-if="!compacto" class="hidden truncate sm:inline">
          {{ seloCurto ? t(`${P}.COM_IA_CURTO`, { nome: comIa.name }) : selo }}
        </span>
      </span>
      <span :class="{ 'sm:hidden': !compacto }">
        <NextButton
          type="button"
          icon="i-lucide-arrow-right-left"
          :aria-label="t(`${P}.BOTAO`)"
          :title="t(`${P}.BOTAO`)"
          aria-haspopup="dialog"
          slate
          faded
          sm
          class="relative before:absolute before:-inset-1.5"
          data-passar-para-celular
          @click="abrir"
        />
      </span>
      <span v-if="!compacto" class="hidden shrink-0 sm:inline-flex">
        <NextButton
          type="button"
          icon="i-lucide-arrow-right-left"
          :label="t(`${P}.BOTAO`)"
          aria-haspopup="dialog"
          slate
          faded
          sm
          class="relative before:absolute before:inset-x-0 before:-inset-y-1.5"
          data-passar-para
          @click="abrir"
        />
      </span>

      <Dialog
        ref="dialogRef"
        :title="t(`${P}.TITULO`)"
        :description="t(`${P}.DESCRICAO`)"
        :show-cancel-button="false"
        :show-confirm-button="false"
        overflow-y-auto
        width="md"
      >
        <div
          v-if="carregando"
          role="status"
          class="py-6 text-center text-sm text-n-slate-11"
        >
          {{ t(`${P}.CARREGANDO`) }}
        </div>

        <div
          v-else-if="falhouAoLer"
          role="alert"
          data-falhou-ao-ler
          class="flex flex-col items-start gap-3 py-2 text-sm text-n-ruby-11"
        >
          {{ t(`${P}.ERRO_LISTA`) }}
          <NextButton
            type="button"
            slate
            faded
            class="min-h-11"
            icon="i-lucide-refresh-cw"
            :label="t('CRM_CAIXAS.LISTA.TENTAR_DE_NOVO')"
            @click="abrir"
          />
        </div>

        <div
          v-else
          ref="listaRef"
          class="flex flex-col gap-4"
          @change="mostrarOpcao"
          @focusin="mostrarOpcao"
          @click.capture="semSegundoClique"
        >
          <label
            v-if="devolver"
            data-devolver
            class="flex min-h-11 cursor-pointer items-center gap-3 rounded-xl border-2 px-3 py-3 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-n-brand"
            :class="
              escolhido === devolver.valor
                ? 'border-n-brand bg-n-blue-3'
                : 'border-n-teal-7 bg-n-teal-2 hover:border-n-teal-9'
            "
          >
            <input
              v-model="escolhido"
              type="radio"
              name="passar-para"
              class="sr-only"
              :value="devolver.valor"
            />
            <span
              class="grid size-8 shrink-0 place-items-center rounded-full bg-n-teal-3 text-n-teal-11"
              aria-hidden="true"
            >
              <span class="i-lucide-undo-2 size-4" />
            </span>
            <span class="flex min-w-0 flex-1 flex-col">
              <span class="text-sm font-semibold text-n-slate-12">
                {{ t(`${P}.DEVOLVER`, { nome: devolver.nome }) }}
              </span>
              <span class="text-xs leading-4 text-n-slate-11">
                {{
                  t(`${P}.DEVOLVER_DESC`, {
                    nome: devolver.nome,
                    agente: nomeDoAgente,
                  })
                }}
              </span>
            </span>
            <span
              v-if="escolhido === devolver.valor"
              data-marca
              class="i-lucide-check size-5 shrink-0 text-n-blue-11"
              aria-hidden="true"
            />
          </label>

          <fieldset class="m-0 flex flex-col gap-2 border-0 p-0">
            <legend class="mb-2 text-sm font-semibold text-n-slate-12">
              {{ t(`${P}.PESSOAS`) }}
            </legend>
            <label
              v-for="item in pessoas"
              :key="item.valor"
              data-opcao-pessoa
              class="flex min-h-11 items-center gap-3 rounded-xl border px-3 py-2 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-n-brand"
              :class="[
                escolhido === item.valor
                  ? 'border-n-brand bg-n-blue-3 ring-1 ring-inset ring-n-brand'
                  : `border-n-weak ${item.comEla ? '' : 'hover:border-n-slate-7'}`,
                item.comEla ? 'cursor-default opacity-60' : 'cursor-pointer',
              ]"
            >
              <input
                v-model="escolhido"
                type="radio"
                name="passar-para"
                class="sr-only"
                :value="item.valor"
                :disabled="item.comEla"
              />
              <Avatar
                :name="item.nome"
                :src="item.foto"
                :size="32"
                :status="item.status"
              />
              <span class="min-w-0 flex-1 truncate text-sm text-n-slate-12">
                {{
                  item.voce ? t(`${P}.VOCE`, { nome: item.nome }) : item.nome
                }}
              </span>
              <span v-if="item.comEla" class="text-xs text-n-slate-11">
                {{ t(`${P}.COM_A_CONVERSA`) }}
              </span>
              <span
                v-if="escolhido === item.valor"
                data-marca
                class="i-lucide-check size-5 shrink-0 text-n-blue-11"
                aria-hidden="true"
              />
            </label>
          </fieldset>

          <fieldset
            v-if="daIa.length"
            class="m-0 flex flex-col gap-2 border-0 p-0"
          >
            <legend class="mb-2 text-sm font-semibold text-n-slate-12">
              {{ t(`${P}.AGENTES`) }}
            </legend>
            <label
              v-for="item in daIa"
              :key="item.valor"
              data-opcao-ia
              class="flex min-h-11 items-center gap-3 rounded-xl border px-3 py-2 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-n-brand"
              :class="[
                escolhido === item.valor
                  ? 'border-n-brand bg-n-blue-3 ring-1 ring-inset ring-n-brand'
                  : `border-n-weak ${item.comEla ? '' : 'hover:border-n-slate-7'}`,
                item.comEla ? 'cursor-default opacity-60' : 'cursor-pointer',
              ]"
            >
              <input
                v-model="escolhido"
                type="radio"
                name="passar-para"
                class="sr-only"
                :value="item.valor"
                :disabled="item.comEla"
              />
              <span
                class="grid size-8 shrink-0 place-items-center rounded-full bg-n-iris-3 text-n-iris-11"
                aria-hidden="true"
              >
                <span class="i-lucide-bot size-4" />
              </span>
              <span
                class="flex min-w-0 flex-1 flex-wrap items-center gap-x-2 gap-y-1"
              >
                <span class="truncate text-sm text-n-slate-12">
                  {{ item.nome }}
                </span>
                <span
                  v-if="item.tipo === 'robo'"
                  class="rounded-md bg-n-iris-3 px-1.5 py-0.5 text-xs font-medium text-n-iris-11"
                >
                  {{ t(`${P}.SELO_EXTERNO`) }}
                </span>
              </span>
              <span v-if="item.comEla" class="text-xs text-n-slate-11">
                {{ t(`${P}.COM_A_CONVERSA`) }}
              </span>
              <span
                v-if="escolhido === item.valor"
                data-marca
                class="i-lucide-check size-5 shrink-0 text-n-blue-11"
                aria-hidden="true"
              />
            </label>
            <p
              v-if="retrato?.sem_robo"
              data-sem-robo
              class="mb-0 flex items-start gap-2 text-xs leading-4 text-n-slate-11"
            >
              <span
                class="i-lucide-info mt-px size-3.5 shrink-0"
                aria-hidden="true"
              />
              {{ t(`${P}.SEM_ROBO`) }}
            </p>
          </fieldset>

          <p v-if="ninguem" class="mb-0 text-sm text-n-amber-11">
            {{ t(`${P}.NINGUEM`) }}
          </p>
        </div>

        <!-- Com muita gente na caixa ou tela baixa, a lista rola; a confirmação, a recusa e os botões ficam à vista. Em tela muito baixa o
        rodapé não prende: ele cobriria a lista inteira. -->
        <template #footer>
          <div
            ref="rodapeRef"
            data-rodape
            class="bottom-0 z-10 [@media(min-height:20rem)]:sticky -mx-6 -mb-6 flex flex-col gap-3 rounded-b-xl border-t border-n-weak bg-n-solid-3 px-6 py-4"
          >
            <p
              v-if="recusa"
              role="alert"
              data-recusa
              class="mb-0 flex items-start gap-2 rounded-xl bg-n-ruby-2 px-3 py-3 text-sm leading-5 text-n-ruby-11"
            >
              <span
                class="i-lucide-circle-alert mt-0.5 size-4 shrink-0"
                aria-hidden="true"
              />
              {{ recusa }}
            </p>
            <div role="status" class="contents">
              <div
                v-if="escolha"
                data-confirmacao
                class="flex items-start gap-2 rounded-xl bg-n-alpha-2 px-3 py-3 text-[0.9375rem] leading-6 text-n-slate-12"
              >
                <span
                  class="mt-1 size-4 shrink-0 text-n-slate-11"
                  :class="
                    escolha.tipo === 'pessoa' || escolha.devolver
                      ? 'i-lucide-user-round'
                      : 'i-lucide-bot'
                  "
                  aria-hidden="true"
                />
                {{ confirmacao }}
              </div>
            </div>
            <button
              v-if="!escolha && escondidas"
              type="button"
              data-ver-mais
              class="m-0 flex min-h-11 w-full items-center justify-center gap-2 rounded-xl border border-solid border-n-weak bg-transparent px-3 py-2 text-sm font-medium text-n-blue-11 hover:bg-n-alpha-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              @click="verMais"
            >
              <span class="i-lucide-chevron-down size-4" aria-hidden="true" />
              {{ t(`${P}.VER_MAIS`, { n: escondidas }) }}
            </button>
            <div class="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
              <NextButton
                type="button"
                slate
                faded
                class="min-h-11 w-full sm:w-auto"
                :label="t(`${P}.CANCELAR`)"
                @click="dialogRef?.close()"
              />
              <NextButton
                v-if="escolha"
                type="button"
                class="min-h-11 w-full sm:w-auto"
                :icon="
                  escolha.devolver
                    ? 'i-lucide-undo-2'
                    : 'i-lucide-arrow-right-left'
                "
                :label="
                  t(escolha.devolver ? `${P}.DEVOLVER` : `${P}.PASSAR_PARA`, {
                    nome: escolha.nome,
                  })
                "
                :disabled="passando"
                :is-loading="passando"
                data-confirmar
                @click="confirmar"
              />
            </div>
          </div>
        </template>
      </Dialog>
    </div>
  </div>
</template>
