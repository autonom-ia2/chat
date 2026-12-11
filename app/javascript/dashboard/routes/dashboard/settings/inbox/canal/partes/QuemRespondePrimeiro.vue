<script setup>
// #3669 — "Quem responde primeiro": o agente de IA do canal ou só as pessoas da equipe. Junta a aba "Agente de IA"
// (piloto agente_ia_por_caixa, #1648) e a "Configuração do Bot" das outras contas (A10: os dois caminhos, a mesma tela).
// A escolha salva na hora, com Desfazer. O servidor decide o que pode: a recusa dele (agente parado, em criação…) aparece
// na própria opção, antes do toque, ou logo abaixo, se mudou entre a leitura e a troca.
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import QuemAtendeAPI from 'dashboard/api/autonomia/quemAtende';
import AgentBotsAPI from 'dashboard/api/agentBots';
import InboxesAPI from 'dashboard/api/inboxes';
import { agenteIaPorCaixaLigado } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useAgenteIaPorCaixa';
import { useJornadaAtiva } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useJornadaAtiva';
import { usePodeAbrir } from 'dashboard/components-next/sidebar/fork/usePodeAbrir';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import CartaoDaParte from './CartaoDaParte.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import NaoCarregou from './NaoCarregou.vue';
import NaoSalvou from './NaoSalvou.vue';
import { useCarga } from './useCarga';
import { useSalvarNaHora } from './useSalvarNaHora';

const props = defineProps({
  inbox: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  // Os dois cartões que leem do servidor falharam juntos: a parte mostra um aviso só, no topo (QuemAtende).
  falhaNoTopo: { type: Boolean, default: false },
});
const emit = defineEmits(['carga']);

const NINGUEM = 'ninguem';
const RECUSAS = [
  'agente_interno',
  'agente_rascunho',
  'agente_parado',
  'agente_ja_e_da_equipe',
  'mudou_agora',
];

const { t } = useI18n();
const tq = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.PRIMEIRO.${chave}`, valores);

const conta = useMapGetter('getCurrentAccountId');
const getAccount = useMapGetter('accounts/getAccount');
const piloto = computed(() =>
  agenteIaPorCaixaLigado(getAccount.value?.(conta.value))
);
const podeMexerEmAgentes = usePermissionGranted('autonomia_manage');
const jornadaAtiva = useJornadaAtiva();
const { podeAbrir } = usePodeAbrir();

const inboxId = computed(() => Number(props.inbox.id));
// Piloto: { agentes, primeiro, opcoes } do servidor. Contas sem o piloto: os robôs da conta e o do canal.
const leitura = ref(null);
const robos = ref([]);
const roboDoCanal = ref(null);

// A seta do link fica grudada na última palavra: quando o texto quebra, ela não cai sozinha na linha de baixo.
const comSeta = texto => {
  const espaco = texto.lastIndexOf(' ');
  return {
    inicio: texto.slice(0, Math.max(espaco, 0)),
    fim: texto.slice(espaco + 1),
  };
};
const chave = agente => `${agente.tipo}:${agente.id}`;
// Nome acessível de cada opção: só o título; selo, recusa e link ficam de fora (o link é um controle à parte).
const idBase = useId();
const idDa = (opcao, parte) =>
  `${idBase}-${opcao.chave.replace(':', '-')}-${parte}`;

const buscar = async () => {
  if (piloto.value) {
    const { data } = await QuemAtendeAPI.daCaixa(inboxId.value);
    leitura.value = data;
    return;
  }
  const [{ data: lista }, { data: doCanal }] = await Promise.all([
    AgentBotsAPI.get(),
    InboxesAPI.getAgentBot(inboxId.value),
  ]);
  robos.value = lista || [];
  roboDoCanal.value = doCanal?.agent_bot?.id ?? null;
};
const { estado: carga, parada, carregar } = useCarga(buscar);
// Falha que não muda sozinha vai como 'parada': o aviso único do topo não promete tentar de novo.
watch(
  [carga, parada],
  ([estado, semVolta]) =>
    emit('carga', estado === 'falhou' && semVolta ? 'parada' : estado),
  { immediate: true }
);
defineExpose({ carregar });

// Quem atende primeiro agora (piloto).
const principal = computed(
  () => leitura.value?.agentes.find(agente => agente.papel === 'porta') || null
);
const equipe = computed(
  () => leitura.value?.agentes.filter(agente => agente.papel === 'area') || []
);

// Agente de outro sistema abre a página dele na lista nova de Agentes; sem a jornada, a lista de Robôs.
const rotaDoAgente = agente => {
  if (agente.tipo === 'plataforma') {
    return { name: 'autonomia_agent_panel', params: { agentId: agente.id } };
  }
  if (!jornadaAtiva) return { name: 'agent_bots' };
  return {
    name: 'autonomia_agent_panel',
    params: { agentId: agente.id },
    query: { origem: 'webhook' },
  };
};

// Ordem pelo nome, sempre a mesma: a opção tocada não pula de lugar quando vira a salva.
const porNome = (a, b) => (a.nome || '').localeCompare(b.nome || '');

// Todas as opções de agente: { chave, nome, recusa, rota, tipo, id }.
const agentes = computed(() => {
  if (piloto.value) {
    const lista = principal.value ? [principal.value] : [];
    (leitura.value?.opcoes || []).forEach(opcao => {
      if (!lista.some(agente => chave(agente) === chave(opcao))) {
        lista.push(opcao);
      }
    });
    return lista
      .filter(
        agente =>
          agente === principal.value ||
          podeMexerEmAgentes.value ||
          agente.tipo === 'webhook'
      )
      .map(agente => ({
        chave: chave(agente),
        nome: agente.name,
        recusa: agente === principal.value ? null : agente.recusa,
        rota: rotaDoAgente(agente),
        tipo: agente.tipo,
        id: agente.id,
      }))
      .sort(porNome);
  }
  return robos.value
    .map(robo => ({
      chave: chave({ tipo: 'webhook', id: robo.id }),
      nome: robo.name,
      recusa: null,
      rota: { name: 'agent_bots' },
      tipo: 'webhook',
      id: robo.id,
    }))
    .sort(porNome);
});

const chaveSalva = () => {
  if (piloto.value) return principal.value ? chave(principal.value) : NINGUEM;
  return roboDoCanal.value
    ? chave({ tipo: 'webhook', id: roboDoCanal.value })
    : NINGUEM;
};

// Nenhum agente de IA na conta: no lugar da escolha, o caminho para criar um (tela 78).
const semIa = computed(() =>
  piloto.value
    ? !principal.value && !(leitura.value?.opcoes || []).length
    : !robos.value.length
);
// Sem autonomia_manage, só troca entre agentes de outro sistema (ou ninguém), como o servidor.
const podeTrocar = computed(
  () =>
    props.podeMudar &&
    (!piloto.value ||
      podeMexerEmAgentes.value ||
      principal.value?.tipo !== 'plataforma')
);
const rotaDeCriar = computed(() =>
  piloto.value ? { name: 'autonomia_agents_builder' } : { name: 'agent_bots' }
);
const podeCriar = computed(
  () => props.podeMudar && podeAbrir(rotaDeCriar.value)
);

const escolhido = ref('');
const recusaDaTroca = ref(null);

const textoDaRecusa = (codigo, nome) =>
  RECUSAS.includes(codigo)
    ? tq(`RECUSA.${codigo.toUpperCase()}`, { nome })
    : '';

// A saída de cada recusa: onde a pessoa resolve e volta para escolher. Sem saída útil (agente interno, mudou agora),
// o texto já diz o que fazer.
const saidaDaRecusa = (codigo, agente) => {
  if (!agente) return null;
  const saidas = {
    agente_rascunho: {
      rota: agente.rota,
      rotulo: tq('TERMINAR', { nome: agente.nome }),
    },
    agente_parado: {
      rota: agente.rota,
      rotulo: tq('ABRIR', { nome: agente.nome }),
    },
    agente_ja_e_da_equipe: {
      rota: { name: 'crm_caixa', params: { inboxId: inboxId.value } },
      rotulo: tq('ABRIR_NO_CRM'),
    },
  };
  const saida = saidas[codigo];
  return saida && podeAbrir(saida.rota) ? saida : null;
};
// Recusas que vieram na hora da troca ficam na opção, como as que já vêm na leitura.
const recusadas = ref({});
// Leitura nova do servidor (troca que deu certo, recarga) vale mais que a recusa guardada: o agente pode ter sido ligado.
watch(leitura, () => {
  recusadas.value = {};
});

const gravar = async valor => {
  recusaDaTroca.value = null;
  const alvo = agentes.value.find(agente => agente.chave === valor) || null;
  // A opção sumiu da lista entre o toque e a gravação: não vira "só as pessoas" por engano.
  if (!alvo && valor !== NINGUEM) throw new Error('opcao_sumiu');
  if (piloto.value) {
    const { data } = await QuemAtendeAPI.trocar(
      inboxId.value,
      alvo && { tipo: alvo.tipo, id: alvo.id }
    );
    leitura.value = data;
    return;
  }
  await InboxesAPI.setAgentBot(inboxId.value, alvo ? alvo.id : null);
  roboDoCanal.value = alvo ? alvo.id : null;
};

const salvar = useSalvarNaHora({
  gravar,
  lerAtual: chaveSalva,
  aoFalhar: (erro, valor) => {
    const codigo = erro?.response?.data?.code;
    if (!RECUSAS.includes(codigo)) return true;
    const agente = agentes.value.find(item => item.chave === valor);
    recusaDaTroca.value = {
      texto: textoDaRecusa(codigo, agente?.nome),
      saida: saidaDaRecusa(codigo, agente),
      // O motivo fica na opção recusada; "mudou agora" não fica em opção nenhuma e vai no próprio aviso.
      naOpcao: codigo !== 'mudou_agora',
    };
    if (codigo === 'mudou_agora') carregar();
    else recusadas.value = { ...recusadas.value, [valor]: codigo };
    return false;
  },
});

// O motivo e a saída já estão na opção recusada; o aviso diz o que ficou valendo.
const quemContinua = computed(() => {
  const nome = agentes.value.find(
    agente => agente.chave === chaveSalva()
  )?.nome;
  return nome ? tq('CONTINUA', { nome }) : tq('CONTINUA_PESSOAS');
});

// A tela mostra o que está salvo, menos enquanto há escolha na pausa ou na fila (senão a opção pula para trás no meio)
// e quando a gravação falhou (aí o que a pessoa escolheu fica, com "Tentar de novo"). Recusa volta ao salvo.
watch(
  () =>
    carga.value === 'pronta' &&
    !salvar.esperando.value &&
    !salvar.falhou.value &&
    chaveSalva(),
  valor => {
    if (valor) escolhido.value = valor;
  },
  { immediate: true }
);

const escolher = valor => {
  if (!podeTrocar.value) return;
  escolhido.value = valor;
  salvar.mudar(valor);
};

const opcoes = computed(() => [
  ...agentes.value.map(agente => {
    const codigo = agente.recusa || recusadas.value[agente.chave];
    return {
      ...agente,
      titulo: agente.nome,
      selo: tq('SELO_IA'),
      texto: '',
      textoDaRecusa: textoDaRecusa(codigo, agente.nome),
      saida: saidaDaRecusa(codigo, agente),
    };
  }),
  {
    chave: NINGUEM,
    titulo: tq('SO_PESSOAS'),
    selo: '',
    texto: tq('SO_PESSOAS_TEXTO'),
    textoDaRecusa: '',
    saida: null,
  },
]);
// Opção que não dá para escolher agora (só ver, ou recusada): aparência de travada, sem parecer apertável.
const travada = opcao => !podeTrocar.value || Boolean(opcao.textoDaRecusa);

// O agente que atende agora, para abrir a página dele.
const agenteSalvo = computed(() =>
  agentes.value.find(agente => agente.chave === chaveSalva())
);
const tambemRecebem = computed(() =>
  equipe.value.length && principal.value
    ? tq('TAMBEM_RECEBEM', {
        agente: principal.value.name,
        nomes: equipe.value.map(agente => agente.name).join(', '),
      })
    : ''
);
</script>

<template>
  <CartaoDaParte
    data-quem-responde-primeiro
    :titulo="tq('TITULO')"
    :apoio="tq('APOIO')"
  >
    <template v-if="carga === 'carregando' && !leitura && !robos.length">
      <p role="status" class="m-0 text-sm text-n-slate-11">
        {{ tq('CARREGANDO') }}
      </p>
      <div data-esqueleto aria-hidden="true" class="grid gap-3 sm:grid-cols-2">
        <span
          v-for="n in 2"
          :key="n"
          class="h-24 rounded-xl bg-n-slate-3 motion-safe:animate-pulse"
        />
      </div>
    </template>

    <NaoCarregou
      v-else-if="carga === 'falhou' && !falhaNoTopo"
      :titulo="tq('NAO_CARREGOU')"
      :caixa="inbox"
      :parada="parada"
      motivo="QUEM_ATENDE"
      @carregar="carregar"
    />
    <p v-else-if="carga === 'falhou'" class="sr-only">
      {{ tq('NAO_CARREGOU') }}
    </p>

    <div
      v-else-if="semIa"
      data-sem-ia
      class="flex flex-col items-start gap-3 p-5 border border-dashed rounded-xl border-n-slate-7"
    >
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ tq('SEM_IA.TITULO') }}
      </p>
      <p class="m-0 text-sm text-n-slate-11">{{ tq('SEM_IA.TEXTO') }}</p>
      <BotaoDaJornada
        v-if="podeCriar"
        data-criar-agente
        icone="i-lucide-sparkles"
        :para="rotaDeCriar"
        :rotulo="tq('SEM_IA.CRIAR')"
      />
      <p v-else class="m-0 text-sm text-n-slate-11">
        {{ tq('SEM_IA.QUEM_CRIA') }}
      </p>
    </div>

    <template v-else>
      <div
        role="radiogroup"
        :aria-label="tq('TITULO')"
        class="grid gap-3 sm:grid-cols-2"
        data-opcoes
      >
        <label
          v-for="opcao in opcoes"
          :key="opcao.chave"
          :data-opcao="opcao.chave"
          class="flex items-start gap-3 p-4 transition rounded-xl ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
          :class="[
            escolhido === opcao.chave
              ? 'bg-n-blue-2 ring-2 ring-n-blue-9'
              : travada(opcao)
                ? 'bg-n-slate-2 ring-1 ring-n-slate-6'
                : 'bg-n-solid-1 ring-1 ring-n-weak dark:ring-n-slate-6',
            travada(opcao)
              ? 'cursor-default'
              : 'cursor-pointer [@media(hover:hover)]:hover:ring-n-blue-8',
          ]"
        >
          <input
            type="radio"
            class="sr-only"
            :name="`quem-responde-primeiro-${inbox.id}`"
            :value="opcao.chave"
            :checked="escolhido === opcao.chave"
            :disabled="travada(opcao)"
            :aria-labelledby="idDa(opcao, 'titulo')"
            :aria-describedby="
              opcao.textoDaRecusa ? idDa(opcao, 'recusa') : undefined
            "
            @change="escolher(opcao.chave)"
          />
          <span
            class="grid mt-0.5 rounded-full shrink-0 size-5 place-items-center ring-2 ring-inset"
            :class="
              escolhido === opcao.chave
                ? 'ring-n-blue-9'
                : travada(opcao)
                  ? 'ring-n-slate-9 bg-n-slate-3'
                  : 'ring-n-slate-8 bg-n-solid-1'
            "
            aria-hidden="true"
          >
            <span
              v-if="escolhido === opcao.chave"
              class="rounded-full size-2.5 bg-n-blue-9"
            />
          </span>
          <span class="flex flex-col min-w-0 gap-1">
            <span class="flex flex-wrap items-center gap-x-2 gap-y-1">
              <span
                :id="idDa(opcao, 'titulo')"
                class="text-base font-semibold text-n-slate-12"
              >
                {{ opcao.titulo }}
              </span>
              <span
                v-if="opcao.selo"
                class="px-2 py-0.5 text-xs font-semibold rounded-full bg-n-slate-3 text-n-slate-11"
              >
                {{ opcao.selo }}
              </span>
            </span>
            <span v-if="opcao.texto" class="text-sm text-n-slate-11">
              {{ opcao.texto }}
            </span>
            <span
              v-if="opcao.textoDaRecusa"
              :id="idDa(opcao, 'recusa')"
              data-recusa-da-opcao
              class="flex items-start gap-1.5 text-sm text-n-amber-12"
            >
              <span
                class="i-lucide-info size-4 shrink-0 mt-0.5"
                aria-hidden="true"
              />
              {{ opcao.textoDaRecusa }}
            </span>
            <router-link
              v-if="opcao.saida"
              :to="opcao.saida.rota"
              data-saida-da-recusa
              class="relative z-10 inline-flex items-center self-start text-sm font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            >
              <span>
                {{ comSeta(opcao.saida.rotulo).inicio }}
                <span class="whitespace-nowrap">
                  {{ comSeta(opcao.saida.rotulo).fim }}
                  <span
                    class="inline-block align-middle i-lucide-arrow-right size-4 ms-1 rtl:rotate-180"
                    aria-hidden="true"
                  />
                </span>
              </span>
            </router-link>
          </span>
        </label>
      </div>

      <AvisoDaJornada
        v-if="recusaDaTroca"
        data-recusa
        alerta
        :titulo="tq('NAO_TROCOU')"
        :texto="recusaDaTroca.naOpcao ? quemContinua : recusaDaTroca.texto"
      >
        <template v-if="recusaDaTroca.saida" #acoes>
          <BotaoDaJornada
            data-saida-da-troca
            icone="i-lucide-arrow-right"
            :para="recusaDaTroca.saida.rota"
            :rotulo="recusaDaTroca.saida.rotulo"
          />
        </template>
      </AvisoDaJornada>
      <NaoSalvou
        v-else-if="salvar.falhou.value"
        :caixa="inbox"
        :salvando="salvar.ocupado.value"
        @tentar="salvar.tentar"
      />
      <SalvoDesfazer
        v-else-if="podeTrocar"
        :estado="salvar.estado.value"
        :desfazendo="salvar.ocupado.value"
        @desfazer="salvar.desfazer"
      />

      <p
        v-if="podeMudar && !podeTrocar"
        data-so-quem-cuida
        class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
      >
        <span class="i-lucide-info size-4 shrink-0 mt-0.5" aria-hidden="true" />
        {{ tq('SO_QUEM_CUIDA') }}
      </p>
      <p
        v-if="tambemRecebem"
        data-tambem-recebem
        class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
      >
        <span
          class="i-lucide-users size-4 shrink-0 mt-0.5 text-n-slate-11"
          aria-hidden="true"
        />
        {{ tambemRecebem }}
      </p>
      <router-link
        v-if="agenteSalvo && podeAbrir(agenteSalvo.rota)"
        :to="agenteSalvo.rota"
        data-abrir-agente
        class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        {{ tq('ABRIR', { nome: agenteSalvo.nome }) }}
        <span
          class="i-lucide-arrow-right size-4 rtl:rotate-180"
          aria-hidden="true"
        />
      </router-link>
    </template>
  </CartaoDaParte>
</template>
