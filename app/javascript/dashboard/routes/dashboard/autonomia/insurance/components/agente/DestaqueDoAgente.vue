<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { messageStamp } from 'shared/helpers/timeHelper';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import RecadoParaQuemAdministra from './RecadoParaQuemAdministra.vue';
import OndeAtendeNaCotacao from './OndeAtendeNaCotacao.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 PR 3/4 — o problema no topo da aba Agente, com o passo que resolve (decisões 3 a 8). Um só: o primeiro na
// ordem da decisão 5. Cada um diz o que fazer e onde tocar, ou que o sistema está resolvendo, ou quem resolve:
//   sem canal / em pausa — "Escolher onde atende" / "Voltar a atender" abrem a gaveta "Onde e quando" aqui mesmo
//     (permissão de agentes); sem ela, o recado pronto para quem administra a conta;
//   conexão — a causa decide (senha, vagas, recusou, caiu, fora, suporte, ainda não conectada, conectando, não lida);
//     o conserto mora na aba Conexão, e o botão leva até lá (permissão da Cotação; sem ela, o recado);
//   sem produto — o conserto é nosso: "Pedir ajuda ao suporte".
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const NS = 'INSURANCE.AGENTE_NOVO.PROBLEMA';
const canManage = useCanManage('insurance_manage');
const canManageAgents = useCanManage('autonomia_manage');

const {
  agente,
  estado,
  nome,
  canal,
  problemas,
  situacaoConexao,
  dadosDaConexao,
  atualizar,
} = useAgenteDaCotacao();

const com = computed(() => ({ agente: nome.value }));

const irParaConexao = () =>
  router.push({
    name: 'autonomia_insurance_connections',
    query: { aba: 'conexao' },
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

const quandoVerificou = computed(() => {
  const em = dadosDaConexao.value?.last_healthcheck_at;
  if (!em) return '';
  const segundos = Math.floor(new Date(em).getTime() / 1000);
  return Number.isFinite(segundos)
    ? messageStamp(segundos, 'd MMM, HH:mm')
    : '';
});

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
  const naConexao = (chave, extra = {}) => ({
    titulo: t(`${c}.${chave}.TITULO`),
    texto: t(`${c}.${chave}.TEXTO`, com.value),
    botao: t(`${c}.${chave}.BOTAO`),
    acao: 'conexao',
    recado: t(`${c}.${chave}.RECADO`, com.value),
    pode: canManage.value,
    ...extra,
  });
  switch (situacao) {
    case 'sem_conexao':
      return { tom: 'azul', icone: 'i-lucide-plug-zap', ...naConexao('SEM_CONEXAO') };
    case 'senha':
      return {
        tom: 'rubi',
        icone: 'i-lucide-key-round',
        ...naConexao('SENHA', { nota: t(`${c}.SENHA.NOTA`) }),
      };
    case 'vagas':
      return { tom: 'rubi', icone: 'i-lucide-users', ...naConexao('VAGAS') };
    case 'recusou':
      return { tom: 'rubi', icone: 'i-lucide-shield-x', ...naConexao('RECUSOU') };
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
        nota: [ultima, t(`${c}.FORA.DEMORANDO`)].filter(Boolean).join(' '),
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
        texto: t(
          `${NS}.SEM_CANAL.${semConexao ? 'TEXTO_SEM_CONEXAO' : 'TEXTO'}`,
          com.value
        ),
        botao: t(`${NS}.SEM_CANAL.BOTAO`, com.value),
        acao: 'gaveta',
        pode: canManageAgents.value,
        recado: t(`${NS}.SEM_CANAL.RECADO`, com.value),
      };
    }
    case 'pausado': {
      const pode = canManageAgents.value;
      let texto = t(`${NS}.PAUSA.TEXTO_SO_VE`, com.value);
      if (pode) {
        texto = canal.value
          ? t(`${NS}.PAUSA.TEXTO_CANAL`, { ...com.value, canal: canal.value })
          : t(`${NS}.PAUSA.TEXTO`, com.value);
      }
      return {
        chave: 'pausado',
        tom: 'azul',
        icone: 'i-lucide-pause',
        titulo: t(`${NS}.PAUSA.TITULO`, com.value),
        texto,
        botao: t(`${NS}.PAUSA.BOTAO`),
        acao: 'gaveta',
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
        titulo: t(`${NS}.SEM_PRODUTO.TITULO`),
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
  else if (acao === 'conexao') irParaConexao();
  else if (acao === 'conferir') conferirDeNovo();
  else pedirAjuda();
};
</script>

<template>
  <div
    v-if="destaque"
    data-destaque-do-agente
    :data-destaque="destaque.chave"
    :role="destaque.tom === 'rubi' ? 'alert' : undefined"
    class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-xl shrink-0 size-10"
      :class="TOM[destaque.tom]"
    >
      <span class="size-5" :class="destaque.icone" />
    </span>
    <div class="flex flex-col flex-1 min-w-0 gap-2">
      <p class="m-0 text-base font-semibold">{{ destaque.titulo }}</p>
      <p class="m-0 text-sm text-n-slate-11">{{ destaque.texto }}</p>
      <div v-if="destaque.pode && destaque.botao" class="mt-1">
        <AgenteBotao
          data-destaque-botao
          tamanho="lg"
          :variante="destaque.secundario ? 'contorno' : 'primario'"
          :carregando="destaque.acao === 'conferir' && conferindo"
          :rotulo-carregando="t(`${NS}.CONEXAO.NAO_LIDA.CONFERINDO`)"
          @click="agir"
        >
          {{ destaque.botao }}
        </AgenteBotao>
      </div>
      <RecadoParaQuemAdministra
        v-else-if="!destaque.pode && destaque.recado"
        class="mt-1"
        :recado="destaque.recado"
        :pedido="destaque.pedido"
      />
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
