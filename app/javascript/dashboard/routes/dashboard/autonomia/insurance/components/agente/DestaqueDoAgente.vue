<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { mensagemDaRecusa } from '../../../agentes/composables/useComecarAAtender';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import RecadoParaQuemAdministra from './RecadoParaQuemAdministra.vue';
import OndeAtendeNaCotacao from './OndeAtendeNaCotacao.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { useCriarOAgente } from './useCriarOAgente';
import { quando } from '../conexao/quando';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';
import { okAntesDaSenha } from '../../../agentes/utils/planoDoContratado';

// #3704 PR 3/4 — o problema no topo da aba Agente, com o passo que resolve (decisões 3 a 8). Um só: o primeiro na
// ordem da decisão 5. Cada um diz o que fazer e onde tocar, ou que o sistema está resolvendo, ou quem resolve:
//   sem canal — "Escolher onde atende" abre a gaveta "Onde e quando" aqui mesmo (permissão de agentes);
//   em pausa — "Voltar a atender" (com o nome do canal, quando é um só) religa direto, nos mesmos canais e no mesmo
//     "quando"; "Mudar onde atende" abre a gaveta (e é o caminho quando não há canal ou o religar falha);
//   sem a permissão, o texto não manda fazer o que a pessoa não pode, e o recado pronto vai para quem administra;
//   conexão — a causa decide (senha, vagas, recusou, caiu, fora, suporte, ainda não conectada, conectando, não lida);
//     o conserto mora na aba Conexão, e o botão leva até lá (permissão da Cotação; sem ela, o recado);
//   sem produto — o conserto é nosso: "Pedir ajuda ao suporte".
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const NS = 'INSURANCE.AGENTE_NOVO.PROBLEMA';
const canManage = useCanManage('insurance_manage');
const canManageAgents = useCanManage('autonomia_manage');

const {
  agente,
  estado,
  nome,
  canais,
  problemas,
  situacaoConexao,
  dadosDaConexao,
  atualizar,
} = useAgenteDaCotacao();

const com = computed(() => ({ agente: nome.value }));
// #3807: no último dia grátis, quem pode dar o OK tem nele o único botão cheio; a senha nova fica em contorno.
const { plano } = usePlanoDaCotacao();
const senhaDepoisDoOk = computed(
  () => Boolean(plano.value?.pode_mudar) && okAntesDaSenha(plano.value)
);

// #3704 (junção PR 2 + PR 3/4) — acabou de criar o agente pela gaveta: o "pronto" fica aqui, numa linha acima do
// título, e não num aviso à parte que repetiria o que falta. O foco vai para a ação do cartão (o botão, ou "Copiar o
// recado" de quem não mexe nos agentes), descrita pelo "pronto" e pelo título: o leitor de tela ouve o que aconteceu,
// o que falta e onde tocar, e Enter já resolve.
const { acabouDeCriar } = useCriarOAgente();
const raiz = ref(null);
watch(
  acabouDeCriar,
  sim => {
    if (!sim) return;
    nextTick(() => {
      const acao = raiz.value?.querySelector('button');
      if (!acao) return;
      acao.setAttribute('aria-describedby', 'destaque-criado destaque-titulo');
      acao.focus();
    });
  },
  { immediate: true }
);

// Senha recusada: `acao=senha` pede à aba Conexão que abra direto no campo da senha; enquanto ela não lê o pedido,
// a aba mostra o formulário da senha nesse estado (#3773).
const irParaConexao = () =>
  router.push({
    name: 'autonomia_insurance_connections',
    query:
      situacaoConexao.value === 'senha'
        ? { aba: 'conexao', acao: 'senha' }
        : { aba: 'conexao' },
  });
const pedirAjuda = () =>
  router.push({
    name: 'central_de_ajuda',
    params: { accountId: route.params.accountId },
  });

// A gaveta "Onde e quando": sem canal, começa a atender; em pausa, volta a atender.
const gavetaAberta = ref(false);
const depoisDaGaveta = () => {
  atualizar();
};

// "Conferir de novo" (conexão não lida): na segunda vez seguida, o suporte aparece.
const conferindo = ref(false);
const tentativas = ref(0);
const conferirDeNovo = async () => {
  conferindo.value = true;
  tentativas.value += 1;
  await atualizar();
  conferindo.value = false;
};

// "hoje às 20h26", do jeito da aba Conexão.
const quandoVerificou = computed(() =>
  quando(t, dadosDaConexao.value?.last_healthcheck_at)
);

// Em pausa, com o canal conhecido: volta a atender ali mesmo, pelo mesmo caminho do "Voltar a atender" da gaveta
// quando o agente já está no canal (liga o agente; canal e "quando" não mudam). Conectar de novo seria recusado: o
// vínculo existe. Falhou: a recusa do servidor, ou "nada mudou", com tentar de novo e "Mudar onde atende" ao lado.
const canalUnico = computed(() =>
  canais.value.length === 1 ? canais.value[0].name : ''
);
const voltando = ref(false);
const voltarFalhou = ref('');
const voltarAAtender = async () => {
  if (voltando.value) return;
  voltando.value = true;
  voltarFalhou.value = '';
  const noCanal = canalUnico.value;
  try {
    await store.dispatch('autonomiaAgents/update', {
      id: agente.value.id,
      enabled: true,
      status: 'active',
    });
  } catch (error) {
    voltarFalhou.value =
      mensagemDaRecusa(error) || t(`${NS}.PAUSA.ERRO`, com.value);
    voltando.value = false;
    return;
  }
  useAlert(
    noCanal
      ? t(`${NS}.PAUSA.VOLTOU`, { ...com.value, canal: noCanal })
      : t(`${NS}.PAUSA.VOLTOU_GERAL`, com.value)
  );
  await atualizar();
  voltando.value = false;
};

const TOM = {
  azul: 'bg-n-blue-3 text-n-blue-11',
  ambar: 'bg-n-amber-3 text-n-amber-11',
  rubi: 'bg-n-ruby-3 text-n-ruby-11',
};

// A conexão vista do Agente. `acao: 'conexao'` leva à aba Conexão; `recado` vale para quem não pode agir lá.
const conexaoDoTopo = situacao => {
  const c = `${NS}.CONEXAO`;
  const ultima = quandoVerificou.value
    ? t(`${c}.ULTIMA`, { quando: quandoVerificou.value })
    : '';
  // Quem só vê lê o que houve sem a ordem que não pode cumprir ("Digite a senha nova"); o recado faz o pedido.
  const naConexao = (chave, extra = {}) => ({
    titulo: t(`${c}.${chave}.TITULO`),
    texto: t(
      `${c}.${chave}.${canManage.value ? 'TEXTO' : 'TEXTO_SO_VE'}`,
      com.value
    ),
    botao: t(`${c}.${chave}.BOTAO`),
    acao: 'conexao',
    recado: t(`${c}.${chave}.RECADO`, com.value),
    pode: canManage.value,
    ...(canManage.value ? extra : {}),
  });
  switch (situacao) {
    case 'sem_conexao':
      return {
        tom: 'azul',
        icone: 'i-lucide-plug-zap',
        ...naConexao('SEM_CONEXAO'),
      };
    case 'senha':
      return {
        tom: 'rubi',
        icone: 'i-lucide-key-round',
        ...naConexao('SENHA', {
          nota: t(`${c}.SENHA.NOTA`),
          secundario: senhaDepoisDoOk.value,
        }),
      };
    case 'vagas':
      return { tom: 'rubi', icone: 'i-lucide-users', ...naConexao('VAGAS') };
    case 'recusou':
      return {
        tom: 'rubi',
        icone: 'i-lucide-shield-x',
        ...naConexao('RECUSOU'),
      };
    case 'conectando':
      return {
        tom: 'azul',
        icone: 'i-lucide-loader-circle',
        titulo: t(`${c}.CONECTANDO.TITULO`),
        texto: t(`${c}.CONECTANDO.TEXTO`),
        botao: t(`${c}.CONECTANDO.BOTAO`),
        acao: 'conexao',
        secundario: true,
        pode: true,
      };
    case 'caiu':
      return {
        tom: 'ambar',
        icone: 'i-lucide-refresh-cw',
        titulo: t(`${c}.CAIU.TITULO`),
        texto: t(`${c}.CAIU.TEXTO`, com.value),
        botao: t(`${NS}.AJUDA`),
        acao: 'ajuda',
        secundario: true,
        nota: ultima,
        pode: true,
      };
    case 'fora':
      return {
        tom: 'ambar',
        icone: 'i-lucide-hourglass',
        titulo: t(`${c}.FORA.TITULO`),
        texto: t(`${c}.FORA.TEXTO`, com.value),
        // O motivo do botão vem antes dele: "não precisa fazer nada", "está demorando?", e só então o suporte.
        antesDoBotao: t(`${c}.FORA.DEMORANDO`),
        nota: ultima,
        botao: t(`${NS}.AJUDA`),
        acao: 'ajuda',
        secundario: true,
        pode: true,
      };
    case 'nao_lida':
      return {
        tom: 'ambar',
        icone: 'i-lucide-triangle-alert',
        titulo: t(`${c}.NAO_LIDA.TITULO`),
        texto: t(`${c}.NAO_LIDA.TEXTO`, com.value),
        botao: t(`${c}.NAO_LIDA.BOTAO`),
        acao: 'conferir',
        pode: true,
        ajudaDepois: tentativas.value > 0 && !conferindo.value,
      };
    case 'bloqueado':
      return {
        tom: 'azul',
        icone: 'i-lucide-wrench',
        titulo: t(`${c}.BLOQUEADO.TITULO`),
        texto: t(`${c}.BLOQUEADO.TEXTO`, com.value),
        botao: t(`${c}.BLOQUEADO.BOTAO`),
        acao: 'ajuda',
        secundario: true,
        pode: true,
      };
    default:
      return {
        tom: 'ambar',
        icone: 'i-lucide-life-buoy',
        titulo: t(`${c}.SUPORTE.TITULO`),
        texto: t(`${c}.SUPORTE.TEXTO`),
        botao: t(`${NS}.AJUDA`),
        acao: 'ajuda',
        pode: true,
      };
  }
};

const textoSemCanal = semConexao => {
  if (!canManageAgents.value) return 'TEXTO_SO_VE';
  return semConexao ? 'TEXTO_SEM_CONEXAO' : 'TEXTO';
};

const destaque = computed(() => {
  switch (estado.value) {
    case 'sem_canal': {
      const semConexao =
        problemas.value.includes('conexao') &&
        situacaoConexao.value === 'sem_conexao';
      return {
        chave: 'sem-canal',
        tom: 'azul',
        icone: 'i-lucide-arrow-right',
        titulo: t(`${NS}.SEM_CANAL.TITULO`, com.value),
        texto: t(`${NS}.SEM_CANAL.${textoSemCanal(semConexao)}`, com.value),
        botao: t(`${NS}.SEM_CANAL.BOTAO`, com.value),
        acao: 'gaveta',
        pode: canManageAgents.value,
        recado: t(`${NS}.SEM_CANAL.RECADO`, com.value),
      };
    }
    case 'pausado': {
      // O topo já diz "em pausa": o cartão diz a consequência e onde, sem repetir. Com mais de um canal, o religar
      // liga em todos, e o texto não nomeia só o primeiro.
      const pode = canManageAgents.value;
      const temCanal = canais.value.length > 0;
      const unico = canalUnico.value;
      return {
        chave: 'pausado',
        tom: 'azul',
        icone: 'i-lucide-pause',
        titulo: unico
          ? t(`${NS}.PAUSA.TITULO_CANAL`, { canal: unico })
          : t(`${NS}.PAUSA.TITULO`),
        botao: unico
          ? t(`${NS}.PAUSA.BOTAO_CANAL`, { canal: unico })
          : t(`${NS}.PAUSA.BOTAO`),
        acao: temCanal ? 'voltar' : 'gaveta',
        mudar: temCanal,
        nota: pode ? t(`${NS}.PAUSA.DE_PROPOSITO`) : '',
        pode,
        recado: t(`${NS}.PAUSA.RECADO`, com.value),
        pedido: t(`${NS}.PAUSA.PEDIDO`),
      };
    }
    case 'conexao':
      return {
        chave: `conexao-${situacaoConexao.value}`,
        ...conexaoDoTopo(situacaoConexao.value),
      };
    case 'sem_produto':
      return {
        chave: 'sem-produto',
        tom: 'ambar',
        icone: 'i-lucide-life-buoy',
        titulo: t(`${NS}.SEM_PRODUTO.TITULO`, com.value),
        texto: t(`${NS}.SEM_PRODUTO.TEXTO`, com.value),
        botao: t(`${NS}.AJUDA`),
        acao: 'ajuda',
        pode: true,
      };
    default:
      return null;
  }
});

const agir = () => {
  const { acao } = destaque.value;
  if (acao === 'gaveta') gavetaAberta.value = true;
  else if (acao === 'voltar') voltarAAtender();
  else if (acao === 'conexao') irParaConexao();
  else if (acao === 'conferir') conferirDeNovo();
  else pedirAjuda();
};
</script>

<template>
  <div
    v-if="destaque"
    ref="raiz"
    data-destaque-do-agente
    :data-destaque="destaque.chave"
    :role="destaque.tom === 'rubi' ? 'alert' : undefined"
    class="flex flex-row items-start gap-3 p-5 shadow-sm sm:gap-4 rounded-2xl bg-n-solid-1 text-n-slate-12"
  >
    <span
      aria-hidden="true"
      class="items-center justify-center hidden rounded-xl shrink-0 sm:flex sm:size-10"
      :class="TOM[destaque.tom]"
    >
      <span class="size-5" :class="destaque.icone" />
    </span>
    <div class="flex flex-col flex-1 min-w-0 gap-2">
      <p
        v-if="acabouDeCriar"
        id="destaque-criado"
        data-destaque-criado
        class="flex items-center gap-1.5 m-0 text-sm font-medium text-n-teal-11"
      >
        <span
          class="i-lucide-circle-check size-4 shrink-0"
          aria-hidden="true"
        />
        {{ t('INSURANCE.AGENTE_CRIAR.CRIADO.NO_TOPO', { agente: nome }) }}
      </p>
      <p id="destaque-titulo" class="m-0 text-base font-semibold">
        {{ destaque.titulo }}
      </p>
      <p v-if="destaque.texto" class="m-0 text-sm text-n-slate-11">
        {{ destaque.texto }}
      </p>
      <p
        v-if="destaque.antesDoBotao"
        data-destaque-antes-do-botao
        class="m-0 text-sm text-n-slate-11"
      >
        {{ destaque.antesDoBotao }}
      </p>
      <div
        v-if="destaque.pode && destaque.botao"
        class="flex flex-wrap items-center gap-3 mt-1"
      >
        <AgenteBotao
          data-destaque-botao
          tamanho="lg"
          :variante="destaque.secundario ? 'contorno' : 'primario'"
          :carregando="
            (destaque.acao === 'conferir' && conferindo) ||
            (destaque.acao === 'voltar' && voltando)
          "
          :rotulo-carregando="
            destaque.acao === 'voltar'
              ? t(`${NS}.PAUSA.VOLTANDO`)
              : t(`${NS}.CONEXAO.NAO_LIDA.CONFERINDO`)
          "
          @click="agir"
        >
          {{ destaque.botao }}
        </AgenteBotao>
        <AgenteBotao
          v-if="destaque.mudar"
          data-destaque-mudar
          tamanho="lg"
          variante="contorno"
          @click="gavetaAberta = true"
        >
          {{ t(`${NS}.PAUSA.MUDAR`) }}
        </AgenteBotao>
      </div>
      <RecadoParaQuemAdministra
        v-else-if="!destaque.pode && destaque.recado"
        class="mt-1"
        :recado="destaque.recado"
        :pedido="destaque.pedido"
      />
      <p
        v-if="destaque.acao === 'voltar' && voltarFalhou"
        data-destaque-voltar-falhou
        role="alert"
        class="m-0 text-sm text-n-ruby-11"
      >
        {{ voltarFalhou }}
      </p>
      <p
        v-if="destaque.nota"
        data-destaque-nota
        class="m-0 mt-1 text-sm text-n-slate-11"
      >
        {{ destaque.nota }}
      </p>
      <div
        v-if="destaque.ajudaDepois"
        data-destaque-de-novo
        class="flex flex-col items-start gap-2 mt-1"
      >
        <p class="m-0 text-sm text-n-slate-11">
          {{ t(`${NS}.CONEXAO.NAO_LIDA.DE_NOVO`) }}
        </p>
        <AgenteBotao
          data-pedir-ajuda
          variante="contorno"
          tamanho="lg"
          @click="pedirAjuda"
        >
          {{ t(`${NS}.AJUDA`) }}
        </AgenteBotao>
      </div>
    </div>
    <OndeAtendeNaCotacao
      v-if="gavetaAberta && agente"
      :agente-id="agente.id"
      :nome="nome"
      modo="voltar"
      @fechar="gavetaAberta = false"
      @pronto="depoisDaGaveta"
    />
  </div>
</template>
