<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { usePermissoesDaJornada } from '../composables/usePermissoesDaJornada';
import {
  PESO_DO_CANAL,
  TIPO_CANAL,
  chaveDoTipoDaCaixa,
  ordenarCanais,
  pesoDoCanal,
  tipoDoCanal,
  trocaNoCanal,
  whatsAppsLivres,
} from '../utils/canais';
import EscolhaRadio from './EscolhaRadio.vue';
import EscolhaDoCanal from './EscolhaDoCanal.vue';
import NotaHorarioDoCanal from './NotaHorarioDoCanal.vue';
import { useHorarioUnicoCaixa } from 'dashboard/composables/useHorarioUnicoCaixa';

// #1181 — "Onde e quando {nome} atende" (protótipo T05 e T10). Onde: caixas da leitura L2 (livre,
// já com outro agente — com troca — ou com outro sistema, que não dá para escolher). Quando: sempre,
// só no horário ou só fora dele, salvo em config.response_window. O horário de cada caixa vem de
// quem usa, em `horarios` ({ [inbox_id]: texto | null }): texto mostra o horário, null quer dizer
// "sem horário" (só "Sempre" fica disponível) e caixa ausente aparece sem horário, sem travar.
// Sem lista suspensa nativa: tudo em cartões-rádio.
// Slot `depoisDeOnde` (#1433): o que vem logo abaixo de "Onde atende" (a gaveta da página põe ali as
// outras caixas em que ele também recebe quando alguém passar).
// #1720 — com `primeiro` ('sim' | 'nao'), "Onde atende" vira a pergunta "{nome} atende primeiro as
// conversas novas?": "Sim, no canal:" (com a lista de canais) ou "Não, só quando alguém passar a
// conversa". Sem `primeiro` (null, a criação), segue a escolha de canal de sempre.
// `horarioDeCada`: no "Não" com canais marcados em "Recebe quando…", o horário é o de cada um deles.
// #3785 — a lista vem na ordem do peso (utils/canais: o WhatsApp livre primeiro). Com algum WhatsApp livre, só ele (e
// a caixa marcada) aparece; as outras ficam em "Ver outros canais", a um toque. A caixa com robô de outro sistema diz
// o caminho: quem pode mexer no canal abre as configurações dele (nova aba); quem não pode, a quem pedir.
// "Quando atende" vem resumido numa linha (a escolha de agora e "Mudar"): o horário é o detalhe, e quase sempre fica
// em "Sempre". "Mudar" abre as três opções, com o foco na marcada. Sem horário no canal, não há o que mudar: a linha
// diz o que falta para atender só no horário da equipe.
const props = defineProps({
  canais: { type: Array, required: true },
  agenteId: { type: Number, default: null },
  nome: { type: String, required: true },
  onde: { type: Number, default: null },
  quando: { type: String, default: 'always' },
  horarios: { type: Object, default: () => ({}) },
  // A L2 falhou e a lista veio só das caixas livres (eligible_inboxes).
  semLeitura: { type: Boolean, default: false },
  primeiro: {
    type: String,
    default: null,
    validator: v => [null, 'sim', 'nao'].includes(v),
  },
  horarioDeCada: { type: Boolean, default: false },
});

const emit = defineEmits(['update:onde', 'update:quando', 'update:primeiro']);

const { t } = useI18n();
const router = useRouter();
const { podeEscolherQuemRecebe, crmLigado, podeConectarCanal } =
  usePermissoesDaJornada();
const { ligado: horarioUnico } = useHorarioUnicoCaixa();

const NS = 'AGENTS.JORNADA.ONDE_QUANDO';
const QUANDO = {
  always: 'SEMPRE',
  business_hours: 'DENTRO',
  outside_business_hours: 'FORA',
};

const opcaoSemTipo = canal => {
  // Regra G (#1788): caixa de que a pessoa não é membro aparece, mas não pode ser escolhida.
  if (canal.alcanca === false) {
    return {
      valor: canal.inbox_id,
      titulo: canal.name,
      texto: t('AGENTS.JORNADA.ONDE_QUANDO.FORA_DO_ALCANCE_TEXTO'),
      desabilitada: true,
    };
  }
  const tipo = tipoDoCanal(canal, props.agenteId);
  if (tipo === TIPO_CANAL.EXTERNO) {
    return {
      valor: canal.inbox_id,
      titulo: t('AGENTS.JORNADA.ONDE_QUANDO.EXTERNO', { canal: canal.name }),
      texto: podeConectarCanal.value
        ? t('AGENTS.JORNADA.ONDE_QUANDO.EXTERNO_TEXTO', { nome: props.nome })
        : t('AGENTS.JORNADA.ONDE_QUANDO.EXTERNO_PEDIR', { nome: props.nome }),
      desabilitada: true,
    };
  }
  if (tipo === TIPO_CANAL.OCUPADO) {
    return {
      valor: canal.inbox_id,
      titulo: t('AGENTS.JORNADA.ONDE_QUANDO.OCUPADO', {
        canal: canal.name,
        agente: canal.occupied_by.agent_name,
      }),
      texto: t('AGENTS.JORNADA.ONDE_QUANDO.OCUPADO_TEXTO', {
        nome: props.nome,
      }),
      ambar: true,
    };
  }
  return { valor: canal.inbox_id, titulo: canal.name };
};

// #1369 — cada caixa diz o tipo de canal (WhatsApp, Instagram, chat do site…).
const opcaoDoCanal = canal => {
  const chave = chaveDoTipoDaCaixa(canal);
  return {
    ...opcaoSemTipo(canal),
    etiqueta: chave ? t(`${NS}.TIPO.${chave}`) : '',
  };
};

const ordenados = computed(() => ordenarCanais(props.canais, props.agenteId));
const verTodos = ref(false);
const principais = computed(() =>
  ordenados.value.filter(
    canal =>
      pesoDoCanal(canal, props.agenteId) === PESO_DO_CANAL.WHATSAPP_LIVRE ||
      canal.inbox_id === props.onde
  )
);
const recolhe = computed(
  () =>
    !verTodos.value &&
    whatsAppsLivres(props.canais, props.agenteId).length > 0 &&
    principais.value.length < ordenados.value.length
);
const visiveis = computed(() =>
  recolhe.value ? principais.value : ordenados.value
);
const escondidos = computed(() =>
  recolhe.value ? ordenados.value.length - principais.value.length : 0
);
const opcoesOnde = computed(() => visiveis.value.map(opcaoDoCanal));

// O caminho da caixa com robô de outro sistema: as configurações dela, para quem pode mexer no canal.
const saidasExternas = computed(() =>
  podeConectarCanal.value
    ? visiveis.value
        .filter(
          canal =>
            canal.alcanca !== false &&
            tipoDoCanal(canal, props.agenteId) === TIPO_CANAL.EXTERNO
        )
        .map(canal => ({
          valor: canal.inbox_id,
          canal: canal.name,
          href: router.resolve({
            name: 'settings_inbox_show',
            // A aba do robô (na tela nova do canal, a parte "Quem atende").
            params: { inboxId: canal.inbox_id, tab: 'bot-configuration' },
          }).href,
        }))
    : []
);

const comPergunta = computed(() => props.primeiro !== null);
const soQuandoPassar = computed(() => props.primeiro === 'nao');
const opcoesPrimeiro = computed(() => [
  { valor: 'sim', titulo: t(`${NS}.PRIMEIRO_SIM`) },
  { valor: 'nao', titulo: t(`${NS}.PRIMEIRO_NAO`) },
]);
// No "Não" não há canal escolhido: o horário de "Quando" não é o de uma caixa só.
const ondeDoHorario = computed(() =>
  soQuandoPassar.value ? null : props.onde
);

const todosOcupados = computed(
  () =>
    props.canais.length > 0 &&
    !props.canais.some(
      canal => tipoDoCanal(canal, props.agenteId) === TIPO_CANAL.LIVRE
    )
);

const troca = computed(() =>
  trocaNoCanal(props.canais, props.onde, props.agenteId)
);

// undefined = caixa fora do mapa (sem texto, sem trava); null = caixa sem horário.
const horarioDe = inboxId =>
  inboxId in props.horarios ? props.horarios[inboxId] : undefined;

const semHorario = computed(
  () => ondeDoHorario.value !== null && horarioDe(ondeDoHorario.value) === null
);

const opcoesQuando = computed(() => {
  const horario = horarioDe(ondeDoHorario.value);
  return Object.entries(QUANDO).map(([valor, chave]) => {
    let texto = '';
    if (valor === 'always') {
      texto = t('AGENTS.JORNADA.ONDE_QUANDO.SEMPRE_TEXTO');
    } else if (horario) {
      texto = t(`${NS}.${chave}_TEXTO`, { horario });
    }
    return {
      valor,
      titulo: t(`${NS}.${chave}`),
      texto,
      desabilitada: valor !== 'always' && semHorario.value,
      // A gravada que não vale mais (canal sem horário): marcada em cinza, com o selo de que foi escolhida antes.
      etiqueta:
        valor !== 'always' && semHorario.value && valor === props.quando
          ? t('AGENTS.JORNADA.ONDE_QUANDO.ESCOLHA_DE_ANTES')
          : '',
    };
  });
});

const abrirQuando = ref(false);
const quandoEl = ref(null);
const atual = computed(
  () =>
    opcoesQuando.value.find(opcao => opcao.valor === props.quando) ||
    opcoesQuando.value[0]
);
const mudarQuando = async () => {
  abrirQuando.value = true;
  await nextTick();
  quandoEl.value?.querySelector('[role="radio"][aria-checked="true"]')?.focus();
};

const escolherOnde = inboxId => {
  emit('update:onde', inboxId);
  if (props.quando !== 'always' && horarioDe(inboxId) === null) {
    emit('update:quando', 'always');
  }
};

const linkQuemRecebe = computed(
  () => router.resolve({ name: 'crm_handoff_settings_index' }).href
);
</script>

<template>
  <div class="flex flex-col gap-5">
    <section data-onde class="flex flex-col gap-2">
      <h3 class="m-0 text-sm font-semibold text-n-slate-12">
        {{
          comPergunta
            ? t(`${NS}.PRIMEIRO_PERGUNTA`, { nome })
            : t('AGENTS.JORNADA.ONDE_QUANDO.ONDE')
        }}
      </h3>
      <EscolhaRadio
        v-if="comPergunta"
        data-primeiro
        :rotulo="t(`${NS}.PRIMEIRO_PERGUNTA`, { nome })"
        :opcoes="opcoesPrimeiro"
        :model-value="primeiro"
        @update:model-value="emit('update:primeiro', $event)"
      >
        <template #depois-sim>
          <EscolhaDoCanal
            v-if="primeiro === 'sim'"
            recuada
            :rotulo="t(`${NS}.PRIMEIRO_CANAL`, { nome })"
            :opcoes="opcoesOnde"
            :model-value="onde"
            :nome="nome"
            :troca="troca"
            :todos-ocupados="todosOcupados"
            :sem-leitura="semLeitura"
            :escondidos="escondidos"
            :saidas="saidasExternas"
            @update:model-value="escolherOnde"
            @ver-todos="verTodos = true"
          />
        </template>
      </EscolhaRadio>
      <EscolhaDoCanal
        v-if="!comPergunta"
        :rotulo="t(`${NS}.ONDE`)"
        :opcoes="opcoesOnde"
        :model-value="onde"
        :nome="nome"
        :troca="troca"
        :todos-ocupados="todosOcupados"
        :sem-leitura="semLeitura"
        :escondidos="escondidos"
        :saidas="saidasExternas"
        @update:model-value="escolherOnde"
        @ver-todos="verTodos = true"
      />
    </section>

    <slot name="depoisDeOnde" />

    <section data-quando class="flex flex-col gap-2">
      <h3 class="m-0 text-sm font-semibold text-n-slate-12">
        {{ t('AGENTS.JORNADA.ONDE_QUANDO.QUANDO') }}
      </h3>
      <div v-if="abrirQuando" ref="quandoEl">
        <EscolhaRadio
          :rotulo="t('AGENTS.JORNADA.ONDE_QUANDO.QUANDO')"
          :opcoes="opcoesQuando"
          :model-value="quando"
          @update:model-value="emit('update:quando', $event)"
        />
      </div>
      <div
        v-else
        data-quando-resumo
        class="flex flex-wrap items-center gap-x-3 gap-y-1"
      >
        <p class="m-0 text-sm text-n-slate-12">
          <span class="font-medium">{{ atual.titulo }}</span>
          <span v-if="atual.texto" class="text-n-slate-11">
            · {{ atual.texto }}</span
          >
        </p>
        <!-- Sem horário só some quando já está em "Sempre": salvo em "só no horário", precisa poder voltar. -->
        <button
          v-if="!semHorario || quando !== 'always'"
          type="button"
          data-mudar-quando
          class="inline-flex items-center text-sm font-medium underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-label="t(`${NS}.MUDAR_QUANDO_ARIA`, { nome })"
          @click="mudarQuando"
        >
          {{ t(`${NS}.MUDAR_QUANDO`) }}
        </button>
      </div>
      <p v-if="semHorario" class="m-0 text-sm text-n-slate-11">
        {{
          t(
            quando === 'always'
              ? 'AGENTS.JORNADA.ONDE_QUANDO.SEM_HORARIO'
              : 'AGENTS.JORNADA.ONDE_QUANDO.SEM_HORARIO_SALVO',
            { nome }
          )
        }}
      </p>
      <p
        v-if="soQuandoPassar && horarioDeCada"
        data-horario-de-cada
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t(`${NS}.HORARIO_DE_CADA`, { nome }) }}
      </p>
      <NotaHorarioDoCanal
        v-if="horarioUnico"
        :inbox-id="ondeDoHorario"
        :horario="horarioDe(ondeDoHorario)"
      />
    </section>

    <div class="flex flex-col gap-1 p-3 text-sm rounded-xl bg-n-blue-2">
      <p class="m-0 text-n-slate-12">
        {{ t('AGENTS.JORNADA.ONDE_QUANDO.QUEM_RECEBE', { nome }) }}
      </p>
      <a
        v-if="podeEscolherQuemRecebe"
        data-quem-recebe
        :href="linkQuemRecebe"
        target="_blank"
        rel="noopener noreferrer"
        class="relative inline-flex items-center gap-1 font-medium underline min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        {{ t('AGENTS.JORNADA.ONDE_QUANDO.ESCOLHER_QUEM_RECEBE') }}
        <span class="i-lucide-external-link size-4" aria-hidden="true" />
        <span class="sr-only">{{ t('AGENTS.JORNADA.COMUM.NOVA_ABA') }}</span>
      </a>
      <p v-else-if="crmLigado" class="m-0 text-n-slate-11">
        {{ t('AGENTS.JORNADA.ONDE_QUANDO.QUEM_RECEBE_SEM_PERMISSAO') }}
      </p>
    </div>
  </div>
</template>
