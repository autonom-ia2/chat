<script setup>
import { computed, onMounted, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useBranding } from 'shared/composables/useBranding';
import AgenteBotao from '../AgenteBotao.vue';
import AgendaEstado from './AgendaEstado.vue';
import ResumoOndeTrabalha from '../onde/ResumoOndeTrabalha.vue';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import { useAgendaDoAgente } from '../../composables/useAgendaDoAgente';
import { useAgendaNovaNaConta } from '../../composables/useAgendaNovaNaConta';
import {
  lerAtendimento,
  useDadosDoAtendimentoLigado,
} from '../../composables/useDadosDoAtendimento';
import {
  formatarNoPais,
  separarTelefone,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { descritorDe } from '../../constants/contratados';
import { resumoDoHorario } from '../../utils/horarioDaEquipe';

// #1181 PR3 (protótipo T07, blocksT07) — os blocos claros da página do agente:
// - Testar: a pergunta vai para a gaveta Testar;
// - resumo com "Alterar": O que sabe, Onde e quando responde, Nome e jeito de falar;
// - Quando passa para a equipe: a frase da Atribuição e "Escolher quem recebe" só para quem pode
//   (DECISOES.md item 8); quem recebe é definido lá, de propósito.
// Agente escrito à mão troca "Mudar conversando" por "Editar instruções". Interno não tem onde e quando. Quem só vê lê
// e testa.
// #3504 — a Lia (cotação) tem a mesma página base dos modelos: O que sabe, Onde e quando, Nome e jeito de falar,
// Endereço e telefone, Marca reuniões e Quando passa para a equipe. A base do agente é a oficial, mantida por nós e
// travada (a linha "Base", sem "Atualizar"). Sem "Testar" (a Lia fica fora do playground, decisão de 30/10, D6).
// #1433 (tema 13): o agente da equipe troca "Onde e quando responde" por "Onde {nome} trabalha" (caixa e
// papel); "Mudar" abre direto nos passos do agente da equipe.
// Tema 14 (#1434): o ajudante não fala com cliente: sem "Testar" (como cliente) e sem "Quando passa para a
// equipe". No lugar, "Quem {nome} ajuda" e "Quando chamar", e cada "Mudar" abre direto os passos do ajudante.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  manual: { type: Boolean, default: false },
  cotacao: { type: Boolean, default: false },
  interno: { type: Boolean, default: false },
  temCanal: { type: Boolean, default: false },
  textoOnde: { type: String, default: '' },
  // #1433: nomes das outras caixas em que ele também recebe quando alguém passa (agente da equipe nelas).
  tambemRecebe: { type: Array, default: () => [] },
  quantasFontes: { type: Number, default: 0 },
  quantasPerguntas: { type: Number, default: 0 },
  // #1426 — materiais que precisam do dono (a revisão não aprovou ou não deu para ler). Só a Fase 2 manda.
  problemasNoMaterial: { type: Number, default: 0 },
  // #1433: linhas da L2 em que o agente está na equipe, ou null quando ele não é agente da equipe.
  equipe: { type: Array, default: null },
  caixas: { type: Array, default: () => [] },
  // #1720 — com a Fase 2, "Onde e quando responde" é uma linha só (`textoOnde`, a mesma do herói) e "Alterar"
  // vale também para quem só recebe quando alguém passa. Sem ela, como antes.
  fase2: { type: Boolean, default: false },
  // Tema 14: { principais: [{ id, name }], quando } quando o agente é ajudante, ou null.
  ajuda: { type: Object, default: null },
  // #3505 — o agente contratado tem a mesma página dos outros. "Nome e jeito de falar" mostra o nome, a corretora e o
  // jeito de atender e abre a gaveta do contratado (`alterarContratado`, 'falar'); "Endereço e telefone" e "Marca
  // reuniões" valem como no agente comum (o servidor soma a agenda e os cartões às ferramentas do modelo); a base é a
  // oficial do modelo, travada (sem Atualizar: a Base de seguros geral poderia contradizer regra do fornecedor); e
  // "Quando passa para a equipe" traz o horário da equipe ('horario'). Sem Mudar conversando: a instrução é nossa.
  contratado: { type: Boolean, default: false },
});

const emit = defineEmits([
  'perguntar',
  'abrir',
  'mudar',
  'escrever',
  'escolherCanal',
  'mudarEquipe',
  'mudarAjuda',
  'alterarAtendimento',
  'alterarContratado',
]);

const { t } = useI18n();
const router = useRouter();
const {
  podeEscolherQuemRecebe,
  podeAbrirAgendamento,
  podeAbrirCotacao,
  crmLigado,
} = usePermissoesDaJornada();
const NS = 'AGENTS.JORNADA.PAGINA';
const base = `blocos-${useId()}`;
const pergunta = ref('');

// #1479 (opção B): com a flag E a Fase 2, bloco próprio "Endereço e telefone", nos dois modos (manual e conversando).
// Fica fora do interno (copiloto) e do ajudante: nenhum fala com o cliente, e o servidor também os pula. A Lia entra
// desde o #3504, com o cartão de contato e o mapa de verdade. Lidos de agente.config.atendimento (useDadosDoAtendimento). Telefone gravado
// que não formata no país aparece como está (E.164), nunca como "ainda não tem telefone".
const comAtendimento = useDadosDoAtendimentoLigado();
const atendimento = computed(() => {
  if (!comAtendimento.value || !props.fase2) return null;
  if (props.interno || props.ajuda) return null;
  const { endereco, telefone } = lerAtendimento(props.agente);
  const separado = telefone ? separarTelefone(telefone) : null;
  const formatado = separado
    ? formatarNoPais(separado.digitos, separado.pais)
    : '';
  return { endereco, telefone: formatado || telefone };
});

const linkQuemRecebe = computed(
  () => router.resolve({ name: 'crm_handoff_settings_index' }).href
);
const { installationName } = useBranding();
// #3504 — o jeito de atender que a corretora escolheu na Lia (`agente.cotacao`), em palavras de gente. Sem a escolha
// gravada (Lia antiga), não chuta: a linha do jeito não aparece.
const JEITOS = ['consultivo', 'objetivo'];
const jeitoDaLia = computed(() => {
  const jeito = props.agente.cotacao?.comportamento;
  return JEITOS.includes(jeito) ? jeito.toUpperCase() : null;
});
const linkCotacao = computed(
  () => router.resolve({ name: 'autonomia_insurance_agent' }).href
);

const perguntar = () => {
  const texto = pergunta.value.trim();
  if (!texto) return;
  pergunta.value = '';
  emit('perguntar', texto);
};

// #1369 — sem o resumo da IA (ele só chega depois que os arquivos e sites são revisados), a frase
// segue a contagem logo abaixo: com arquivo ou site, não diz que sabe só a conversa.
// #3504: a Lia não nasce de conversa; ela usa a base oficial e o que a corretora mandar.
const textoSabe = computed(() => {
  if (props.agente.knowledge_summary) return props.agente.knowledge_summary;
  // #3505: o contratado não aprende conversando; sabe o material oficial do modelo.
  if (props.contratado) {
    return t('AGENTS.CONTRATADOS.PAGINA.SABE_TEXTO', { nome: props.nome });
  }
  if (props.cotacao) {
    return t(
      `${NS}.BLOCO_SABE.${props.quantasFontes ? 'COTACAO_COM_FONTES' : 'COTACAO_TEXTO'}`,
      { nome: props.nome }
    );
  }
  if (!props.quantasFontes) {
    return t(`${NS}.BLOCO_SABE.TEXTO`, { nome: props.nome });
  }
  return t(
    `${NS}.BLOCO_SABE.TEXTO_COM_FONTES`,
    { nome: props.nome },
    props.quantasFontes
  );
});

// #1253 — Marca reuniões: a mesma regra do "Marcar reuniões" do painel antigo (useAgendaDoAgente).
// Só com a agenda nova na conta (`crm_booking_v2`); some no agente sem agenda e quando a API de páginas
// responde erro (inclusive para quem não vê Agendamento). A Lia entra desde o #3504; o contratado, desde o #3505.
const agendaNaConta = useAgendaNovaNaConta();
const agenda = useAgendaDoAgente(() => props.agente);
const comAgenda = computed(() => agendaNaConta.value);
const mostrarAgenda = computed(
  () => comAgenda.value && agenda.disponivel.value
);
// #1181 (item A) — a frase diz o estado real da página salva (AgendaEstado).
const estadoAgenda = computed(() => agenda.estadoDe(agenda.paginaSalva.value));
const paginaAgenda = computed(() => {
  const pagina = agenda.paginaDe(agenda.paginaSalva.value);
  return pagina ? agenda.tituloDaPagina(pagina) : '';
});
const linkPaginas = computed(() =>
  podeAbrirAgendamento.value
    ? router.resolve({ name: 'settings_booking' }).href
    : ''
);

onMounted(() => {
  if (comAgenda.value) agenda.carregar();
});

// #3505 — o que o contratado mostra no lugar do que o agente comum muda conversando. O material dele é só de ler:
// "O que sabe" diz "Ver", mesmo para quem gerencia.
const mudaSabe = computed(() => props.podeGerenciar && !props.contratado);
const doContratado = computed(() => props.agente.contratado || {});
const objetivo = computed(
  () => doContratado.value.comportamento === 'objetivo'
);
const jeitoDoContratado = computed(() =>
  t('AGENTS.CONTRATADOS.PAGINA.FALAR_JEITO', {
    jeito: objetivo.value
      ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO')
      : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO'),
    texto: objetivo.value
      ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO_TEXTO')
      : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO_TEXTO'),
  })
);
const baseOficial = computed(() => {
  const prefixo = descritorDe(doContratado.value.modelo)?.prefixo;
  return prefixo ? t(`${prefixo}.PAGINA.BASE_OFICIAL`) : '';
});
const horarioDaEquipe = computed(() =>
  resumoDoHorario(
    t,
    'AGENTS.CONTRATADOS.HORARIO',
    doContratado.value.horario_equipe
  )
);
</script>

<template>
  <div class="flex flex-col gap-4">
    <section
      v-if="!cotacao && !ajuda"
      data-bloco="testar"
      :aria-labelledby="`${base}-testar`"
      class="flex flex-col gap-3 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    >
      <div class="flex items-start gap-3">
        <span
          class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
          aria-hidden="true"
        >
          <span class="i-lucide-flask-conical size-5 text-n-slate-11" />
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <h2
            :id="`${base}-testar`"
            class="m-0 text-base font-semibold text-n-slate-12"
          >
            {{ t(`${NS}.BLOCO_TESTAR.TITULO`) }}
          </h2>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.BLOCO_TESTAR.TEXTO`) }}
          </p>
        </div>
      </div>
      <form
        class="relative flex flex-col gap-2 sm:flex-row"
        @submit.prevent="perguntar"
      >
        <label :for="`${base}-pergunta`" class="sr-only">
          {{ t(`${NS}.BLOCO_TESTAR.PERGUNTE`, { nome }) }}
        </label>
        <input
          :id="`${base}-pergunta`"
          v-model="pergunta"
          data-pergunta
          autocomplete="off"
          :placeholder="t(`${NS}.BLOCO_TESTAR.PERGUNTE`, { nome })"
          class="flex-1 min-w-0 px-3 text-base rounded-xl min-h-12 bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 border-0 !mb-0 text-n-slate-12 placeholder:text-n-slate-10"
        />
        <AgenteBotao
          type="submit"
          data-perguntar
          variante="contorno"
          tamanho="lg"
          class="w-full sm:w-auto"
        >
          {{ t(`${NS}.BLOCO_TESTAR.ENVIAR`) }}
        </AgenteBotao>
      </form>
    </section>

    <section
      data-bloco="resumo"
      :aria-label="t(`${NS}.RESUMO`, { nome })"
      class="flex flex-col shadow-sm divide-y rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 divide-n-weak"
    >
      <div
        data-linha="sabe"
        role="group"
        :aria-labelledby="`${base}-sabe`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-book-open size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-sabe`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t(`${NS}.BLOCO_SABE.TITULO`) }}
            </h3>
            <p class="m-0 text-sm text-n-slate-12">{{ textoSabe }}</p>
            <p class="flex items-center gap-1 m-0 text-sm text-n-slate-11">
              <span
                :class="
                  quantasFontes
                    ? 'i-lucide-file-text'
                    : 'i-lucide-message-circle'
                "
                class="size-4 shrink-0"
                aria-hidden="true"
              />
              {{
                quantasFontes
                  ? t(
                      `${NS}.BLOCO_SABE.N_FONTES`,
                      { n: quantasFontes },
                      quantasFontes
                    )
                  : t(
                      `${NS}.BLOCO_SABE.${cotacao ? 'COTACAO_NADA' : 'SO_CONVERSA'}`
                    )
              }}
            </p>
            <p
              v-if="podeGerenciar && quantasPerguntas"
              data-perguntas-para-conferir
              class="flex items-center gap-1.5 px-2.5 py-1 m-0 text-sm font-medium rounded-lg w-fit bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
            >
              <span
                class="i-lucide-info size-4 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{
                t(
                  `${NS}.BLOCO_SABE.N_PERGUNTAS`,
                  { n: quantasPerguntas },
                  quantasPerguntas
                )
              }}
            </p>
            <p
              v-if="podeGerenciar && problemasNoMaterial"
              data-problemas-no-material
              class="flex items-center gap-1.5 px-2.5 py-1 m-0 text-sm font-medium rounded-lg w-fit bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
            >
              <span
                class="i-lucide-hand size-4 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{
                t(
                  `${NS}.BLOCO_SABE.N_PROBLEMAS`,
                  { n: problemasNoMaterial },
                  problemasNoMaterial
                )
              }}
            </p>
          </div>
        </div>
        <AgenteBotao
          data-alterar="sabe"
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="
            mudaSabe
              ? t(`${NS}.BLOCO_SABE.ALTERAR_ARIA`)
              : t(`${NS}.BLOCO_SABE.VER_ARIA`)
          "
          @click="emit('abrir', 'sabe')"
        >
          {{ mudaSabe ? t(`${NS}.ALTERAR`) : t(`${NS}.VER`) }}
        </AgenteBotao>
      </div>

      <template v-if="ajuda">
        <div
          data-linha="quem-ajuda"
          role="group"
          :aria-labelledby="`${base}-quem-ajuda`"
          class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
        >
          <div class="flex items-start flex-1 min-w-0 gap-3">
            <span
              class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-iris-3"
              aria-hidden="true"
            >
              <span class="i-lucide-bot size-5 text-n-iris-11" />
            </span>
            <div class="flex flex-col flex-1 min-w-0 gap-1">
              <h3
                :id="`${base}-quem-ajuda`"
                class="m-0 text-sm font-semibold text-n-slate-11"
              >
                {{ t('AGENTS.JORNADA.AJUDANTE.QUEM_AJUDA', { nome }) }}
              </h3>
              <p data-quem-ajuda class="m-0 text-sm text-n-slate-12">
                {{
                  ajuda.principais.length
                    ? ajuda.principais
                        .map(principal => principal.name)
                        .join(', ')
                    : t('AGENTS.JORNADA.AJUDANTE.NINGUEM', { nome })
                }}
              </p>
              <p class="m-0 text-sm text-n-slate-11">
                {{ t('AGENTS.JORNADA.AJUDANTE.NUNCA_CLIENTE', { nome }) }}
              </p>
            </div>
          </div>
          <AgenteBotao
            v-if="podeGerenciar"
            data-mudar-ajuda="quem"
            class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
            variante="fantasma"
            :aria-label="t('AGENTS.JORNADA.AJUDANTE.MUDAR_ARIA', { nome })"
            @click="emit('mudarAjuda', 'quem')"
          >
            {{ t('AGENTS.JORNADA.ONDE.MUDAR') }}
          </AgenteBotao>
        </div>
        <div
          data-linha="quando-chamar"
          role="group"
          :aria-labelledby="`${base}-quando-chamar`"
          class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
        >
          <div class="flex items-start flex-1 min-w-0 gap-3">
            <span
              class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
              aria-hidden="true"
            >
              <span class="i-lucide-bell-ring size-5 text-n-slate-11" />
            </span>
            <div class="flex flex-col flex-1 min-w-0 gap-1">
              <h3
                :id="`${base}-quando-chamar`"
                class="m-0 text-sm font-semibold text-n-slate-11"
              >
                {{ t('AGENTS.JORNADA.AJUDANTE.QUANDO.ROTULO') }}
              </h3>
              <p data-quando-chamar class="m-0 text-sm text-n-slate-12">
                {{
                  ajuda.quando ||
                  t('AGENTS.JORNADA.AJUDANTE.QUANDO.SEM_LEITURA')
                }}
              </p>
            </div>
          </div>
          <AgenteBotao
            v-if="podeGerenciar"
            data-mudar-ajuda="quando"
            class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
            variante="fantasma"
            :aria-label="
              t('AGENTS.JORNADA.AJUDANTE.MUDAR_QUANDO_ARIA', { nome })
            "
            @click="emit('mudarAjuda', 'quando')"
          >
            {{ t('AGENTS.JORNADA.ONDE.MUDAR') }}
          </AgenteBotao>
        </div>
      </template>

      <div
        v-else-if="equipe"
        data-linha="onde-trabalha"
        role="group"
        :aria-labelledby="`${base}-onde-trabalha`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-map-pin size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-2">
            <h3
              :id="`${base}-onde-trabalha`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t('AGENTS.JORNADA.ONDE.TITULO', { nome }) }}
            </h3>
            <ResumoOndeTrabalha
              v-if="equipe.length"
              :canais="equipe"
              :caixas="caixas"
            />
            <p v-else class="m-0 text-sm text-n-slate-12">
              {{ t('AGENTS.JORNADA.ONDE.RECEBE') }}
            </p>
            <!-- #1433: aqui entra "Escolher de quais funis ele cuida", quando a tela do CRM existir
              (a rota vem do Multifunnel, #1447). Até lá, sem botão. -->
          </div>
        </div>
        <AgenteBotao
          v-if="podeGerenciar"
          data-mudar-equipe
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="t('AGENTS.JORNADA.ONDE.MUDAR_ARIA', { nome })"
          @click="emit('mudarEquipe')"
        >
          {{ t('AGENTS.JORNADA.ONDE.MUDAR') }}
        </AgenteBotao>
      </div>

      <div
        v-else-if="!interno"
        data-linha="onde"
        role="group"
        :aria-labelledby="`${base}-onde`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-map-pin size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-onde`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t(`${NS}.BLOCO_ONDE.TITULO`) }}
            </h3>
            <p
              v-if="fase2"
              data-resumo-onde
              class="m-0 text-sm text-n-slate-12"
            >
              {{ textoOnde }}
            </p>
            <p v-else class="m-0 text-sm text-n-slate-12">
              {{ temCanal ? textoOnde : t(`${NS}.NENHUM_CANAL`) }}
            </p>
            <p
              v-if="!fase2 && tambemRecebe.length"
              data-tambem-recebe
              class="m-0 text-sm text-n-slate-12"
            >
              {{
                t(`${NS}.BLOCO_ONDE.TAMBEM`, {
                  caixas: tambemRecebe.join(', '),
                })
              }}
            </p>
          </div>
        </div>
        <template v-if="podeGerenciar">
          <AgenteBotao
            v-if="temCanal || (fase2 && tambemRecebe.length)"
            data-alterar="onde"
            class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
            variante="fantasma"
            :aria-label="t(`${NS}.BLOCO_ONDE.ALTERAR_ARIA`)"
            @click="emit('abrir', 'onde')"
          >
            {{ t(`${NS}.ALTERAR`) }}
          </AgenteBotao>
          <AgenteBotao
            v-else
            data-escolher-canal
            class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
            variante="contorno"
            @click="emit('escolherCanal')"
          >
            {{ t(`${NS}.BLOCO_ONDE.ESCOLHER_CANAL`) }}
          </AgenteBotao>
        </template>
      </div>

      <!-- #3530: a linha "Ligações" (LinhaLigacoes), logo depois de onde e quando responde, quando a página a manda. -->
      <slot name="ligacoes" />

      <div
        data-linha="jeito"
        role="group"
        :aria-labelledby="`${base}-jeito`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-smile size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-jeito`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t(`${NS}.BLOCO_JEITO.TITULO`) }}
            </h3>
            <template v-if="contratado">
              <p class="m-0 text-sm text-n-slate-12">
                {{
                  t('AGENTS.CONTRATADOS.PAGINA.FALAR_NOME', {
                    nome,
                    corretora: doContratado.nome_corretora,
                  })
                }}
              </p>
              <p data-resumo-jeito class="m-0 text-sm text-n-slate-11">
                {{ jeitoDoContratado }}
              </p>
              <p
                data-resumo-sobre
                class="m-0 text-sm text-n-slate-11"
                :class="{ 'line-clamp-2': doContratado.sobre_corretora }"
              >
                {{
                  doContratado.sobre_corretora
                    ? t('AGENTS.CONTRATADOS.PAGINA.FALAR_SOBRE', {
                        sobre: doContratado.sobre_corretora,
                      })
                    : t('AGENTS.CONTRATADOS.PAGINA.FALAR_SEM_SOBRE', { nome })
                }}
              </p>
            </template>
            <template v-else-if="cotacao">
              <p data-jeito-da-lia class="m-0 text-sm text-n-slate-12">
                {{
                  agente.cotacao?.nome_corretora
                    ? t(`${NS}.BLOCO_JEITO.COTACAO`, {
                        nome,
                        corretora: agente.cotacao.nome_corretora,
                      })
                    : t(`${NS}.BLOCO_JEITO.COTACAO_SO_NOME`, { nome })
                }}
              </p>
              <p v-if="jeitoDaLia" class="m-0 text-sm text-n-slate-11">
                {{ t(`${NS}.BLOCO_JEITO.JEITO.${jeitoDaLia}`) }}
              </p>
              <p
                data-jeito-fixo
                class="flex items-start gap-1 m-0 text-sm text-n-slate-11"
              >
                <span
                  class="i-lucide-lock size-4 shrink-0 mt-0.5"
                  aria-hidden="true"
                />
                {{ t(`${NS}.BLOCO_JEITO.COTACAO_FIXO`, { nome }) }}
              </p>
            </template>
            <p v-else class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.BLOCO_JEITO.TEXTO`, { nome }) }}
            </p>
            <p
              v-if="manual && !cotacao"
              class="flex items-center gap-1 m-0 text-sm text-n-slate-11"
            >
              <span
                class="i-lucide-pencil size-4 shrink-0"
                aria-hidden="true"
              />
              {{ t(`${NS}.BLOCO_JEITO.MANUAL`) }}
            </p>
          </div>
        </div>
        <AgenteBotao
          v-if="podeGerenciar && contratado"
          data-alterar="falar"
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="t(`${NS}.BLOCO_JEITO.ALTERAR_ARIA`)"
          @click="emit('alterarContratado', 'falar')"
        >
          {{ t(`${NS}.ALTERAR`) }}
        </AgenteBotao>
        <template v-else-if="podeGerenciar && !cotacao">
          <AgenteBotao
            v-if="manual"
            data-alterar="instrucoes"
            class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
            variante="fantasma"
            @click="emit('escrever')"
          >
            {{ t(`${NS}.EDITAR_INSTRUCOES`) }}
          </AgenteBotao>
          <AgenteBotao
            v-else
            data-alterar="jeito"
            class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
            variante="fantasma"
            :aria-label="t(`${NS}.BLOCO_JEITO.ALTERAR_ARIA`)"
            @click="emit('mudar', 'jeito')"
          >
            {{ t(`${NS}.ALTERAR`) }}
          </AgenteBotao>
        </template>
      </div>

      <div
        v-if="atendimento"
        data-linha="atendimento"
        role="group"
        :aria-labelledby="`${base}-atendimento`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-contact size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-atendimento`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t(`${NS}.ATENDIMENTO.TITULO`) }}
            </h3>
            <template v-if="atendimento.endereco || atendimento.telefone">
              <p class="m-0 text-sm text-n-slate-12">
                {{ t(`${NS}.ATENDIMENTO.TEXTO`, { nome }) }}
              </p>
              <p
                v-if="atendimento.endereco"
                data-resumo-endereco
                class="flex items-start gap-1 m-0 text-sm text-n-slate-11"
              >
                <span
                  class="i-lucide-map-pin size-4 shrink-0 mt-0.5"
                  aria-hidden="true"
                />
                {{
                  t(`${NS}.ATENDIMENTO.ENDERECO`, {
                    endereco: atendimento.endereco,
                  })
                }}
              </p>
              <p
                v-if="atendimento.telefone"
                data-resumo-telefone
                class="flex items-start gap-1 m-0 text-sm text-n-slate-11"
              >
                <span
                  class="i-lucide-phone size-4 shrink-0 mt-0.5"
                  aria-hidden="true"
                />
                {{
                  t(`${NS}.ATENDIMENTO.TELEFONE`, {
                    telefone: atendimento.telefone,
                  })
                }}
              </p>
            </template>
            <p
              v-else
              data-atendimento-vazio
              class="m-0 text-sm text-n-slate-12"
            >
              {{ t(`${NS}.ATENDIMENTO.VAZIO`, { nome }) }}
            </p>
          </div>
        </div>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar="atendimento"
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="t(`${NS}.ATENDIMENTO.ALTERAR_ARIA`)"
          @click="emit('alterarAtendimento')"
        >
          {{
            atendimento.endereco || atendimento.telefone
              ? t(`${NS}.ALTERAR`)
              : t(`${NS}.ATENDIMENTO.ADICIONAR`)
          }}
        </AgenteBotao>
      </div>

      <!-- #1429 F3: a linha "Base de seguros" (BaseDoAgenteLinha), quando a página a manda. -->
      <slot name="base" />

      <!-- #3504: na Lia, a base oficial (condições gerais e manual de cotação), mantida por nós e travada. -->
      <div
        v-if="cotacao"
        data-linha="base-oficial"
        role="group"
        :aria-labelledby="`${base}-base-oficial`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-shield-check size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-base-oficial`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t(`${NS}.BASE_OFICIAL.TITULO`) }}
            </h3>
            <p class="m-0 text-sm text-n-slate-12">
              {{
                t(`${NS}.BASE_OFICIAL.TEXTO`, {
                  nome,
                  installationName,
                })
              }}
            </p>
            <p class="flex items-start gap-1 m-0 text-sm text-n-slate-11">
              <span
                class="i-lucide-lock size-4 shrink-0 mt-0.5"
                aria-hidden="true"
              />
              {{ t(`${NS}.BASE_OFICIAL.TRAVADA`) }}
            </p>
          </div>
        </div>
        <a
          v-if="podeAbrirCotacao"
          data-abrir-cotacao
          :href="linkCotacao"
          class="inline-flex items-center gap-1 text-sm font-semibold underline min-h-11 shrink-0 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        >
          {{ t(`${NS}.BASE_OFICIAL.ABRIR`) }}
          <span
            class="i-lucide-arrow-right size-4 rtl:rotate-180"
            aria-hidden="true"
          />
        </a>
      </div>

      <div
        v-if="contratado && baseOficial"
        data-linha="base-oficial"
        role="group"
        :aria-labelledby="`${base}-base-oficial`"
        class="flex items-start gap-3 p-5"
      >
        <span
          class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
          aria-hidden="true"
        >
          <span class="i-lucide-shield-check size-5 text-n-slate-11" />
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <h3
            :id="`${base}-base-oficial`"
            class="m-0 text-sm font-semibold text-n-slate-11"
          >
            {{ t('AGENTS.CONTRATADOS.PAGINA.BASE_TITULO') }}
          </h3>
          <p class="flex items-start gap-1 m-0 text-sm text-n-slate-12">
            <span
              class="i-lucide-lock size-4 shrink-0 mt-0.5 text-n-slate-11"
              aria-hidden="true"
            />
            {{ baseOficial }}
          </p>
        </div>
      </div>

      <div
        v-if="mostrarAgenda"
        data-linha="agenda"
        role="group"
        :aria-labelledby="`${base}-agenda`"
        class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
      >
        <div class="flex items-start flex-1 min-w-0 gap-3">
          <span
            class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-calendar-check size-5 text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <h3
              :id="`${base}-agenda`"
              class="m-0 text-sm font-semibold text-n-slate-11"
            >
              {{ t(`${NS}.BLOCO_AGENDA.TITULO`) }}
            </h3>
            <AgendaEstado
              :estado="estadoAgenda"
              :nome="nome"
              :pagina="paginaAgenda"
              :link-paginas="linkPaginas"
              :gerencia="podeGerenciar"
            />
          </div>
        </div>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar="agenda"
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="t(`${NS}.BLOCO_AGENDA.ALTERAR_ARIA`)"
          @click="emit('abrir', 'agenda')"
        >
          {{ t(`${NS}.ALTERAR`) }}
        </AgenteBotao>
      </div>
    </section>

    <section
      v-if="!ajuda"
      data-bloco="passa"
      :aria-labelledby="`${base}-passa`"
      class="flex flex-col gap-3 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    >
      <div class="flex items-start gap-3">
        <span
          class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
          aria-hidden="true"
        >
          <span class="i-lucide-users size-5 text-n-slate-11" />
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <h2
            :id="`${base}-passa`"
            class="m-0 text-base font-semibold text-n-slate-12"
          >
            {{ t(`${NS}.BLOCO_PASSA.TITULO`) }}
          </h2>
          <p class="m-0 text-sm text-n-slate-11">
            {{
              t(`${NS}.BLOCO_PASSA.${cotacao ? 'COTACAO' : 'TEXTO'}`, { nome })
            }}
          </p>
        </div>
      </div>
      <a
        v-if="podeEscolherQuemRecebe"
        data-quem-recebe
        :href="linkQuemRecebe"
        target="_blank"
        rel="noopener noreferrer"
        class="relative inline-flex items-center gap-1 text-sm font-semibold underline min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        {{ t('AGENTS.JORNADA.ONDE_QUANDO.ESCOLHER_QUEM_RECEBE') }}
        <span class="i-lucide-external-link size-4" aria-hidden="true" />
        <span class="sr-only">{{ t('AGENTS.JORNADA.COMUM.NOVA_ABA') }}</span>
      </a>
      <p
        v-else-if="crmLigado"
        data-sem-permissao
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t('AGENTS.JORNADA.ONDE_QUANDO.QUEM_RECEBE_SEM_PERMISSAO') }}
      </p>
      <div
        v-if="contratado"
        data-horario-da-equipe
        role="group"
        :aria-labelledby="`${base}-horario`"
        class="flex flex-col items-stretch gap-3 pt-3 border-t sm:flex-row sm:items-start border-n-weak"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-1 pl-12">
          <h3
            :id="`${base}-horario`"
            class="m-0 text-sm font-semibold text-n-slate-11"
          >
            {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO') }}
          </h3>
          <template v-if="horarioDaEquipe.length">
            <p
              v-for="grupo in horarioDaEquipe"
              :key="grupo"
              class="m-0 text-sm text-n-slate-12 first-letter:uppercase"
            >
              {{ grupo }}
            </p>
          </template>
          <template v-else>
            <p
              class="flex items-center gap-1.5 m-0 text-sm font-medium text-n-slate-12"
            >
              <span
                class="i-lucide-circle-dashed size-4 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO_NAO_INFORMADO') }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO_SEM', { nome }) }}
            </p>
          </template>
        </div>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-horario
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="
            horarioDaEquipe.length
              ? t('AGENTS.CONTRATADOS.PAGINA.ALTERAR_HORARIO_ARIA')
              : t('AGENTS.CONTRATADOS.PAGINA.INFORMAR_HORARIO_ARIA')
          "
          @click="emit('alterarContratado', 'horario')"
        >
          {{
            horarioDaEquipe.length
              ? t(`${NS}.ALTERAR`)
              : t('AGENTS.CONTRATADOS.PAGINA.INFORMAR')
          }}
        </AgenteBotao>
      </div>
      <p
        v-if="podeGerenciar && !contratado && !cotacao"
        class="m-0 text-sm text-n-slate-11"
      >
        {{
          manual
            ? t(`${NS}.BLOCO_PASSA.MANUAL`, { nome })
            : t(`${NS}.BLOCO_PASSA.MUDAR`, { nome })
        }}
      </p>
    </section>
  </div>
</template>
