<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import AjudaDaCotacao from './AjudaDaCotacao.vue';
import DestaqueDaFalha from './DestaqueDaFalha.vue';
import SenhaNova from './SenhaNova.vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useFalhaDaConexao } from './useFalhaDaConexao';
import { useTrocaASenha } from './useTrocaASenha';
import { useAlertasDaConexao } from './useAlertasDaConexao';
import PassoSemProduto from './PassoSemProduto.vue';
import AvisoDeRecusa from './AvisoDeRecusa.vue';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';

// #3703 PR 1 — o topo da página Cotação quando a aba é a Conexão com o Aggilizador. A frase fala do objetivo: o
// Agente de Cotação cotando para o cliente, não só a conexão (decisão 4). Quando falta um passo para isso (criar o
// agente, escolher onde ele atende), o passo vem no destaque, com o botão que resolve. Quando a leitura falha, o
// problema vem aqui, com "Abrir de novo" e, na segunda vez, o suporte.
// #3703 PR 3 e 5: nas falhas e em quem não pode conectar aqui, a frase, o selo e o destaque saem de useFalhaDaConexao.
const { t } = useI18n();
const router = useRouter();
const route = useRoute();
const NS = 'INSURANCE.CONEXAO_NOVA';
const canManage = useCanManage('insurance_manage');
// Escolher o canal do agente é na página dele, que pede a permissão de agentes.
const canManageAgents = useCanManage('autonomia_manage');

const {
  conexao,
  agente,
  falhas,
  situacaoDoAgente,
  senhaAceita,
  telaPara,
  carregar,
} = useConexaoDaCotacao();

const tela = computed(() => telaPara(canManage.value));
const { config: falha } = useFalhaDaConexao();
// "Trocou a senha?" no Desconectar abre aqui a senha nova, com a conexão funcionando.
const { aberta: senhaNovaAberta, pedidaPeloEndereco } = useTrocaASenha();
// `?acao=senha` (o "Digitar a senha nova" da aba Agente): com a conexão de pé e quem pode trocar, a aba abre já no
// campo da senha, nos estados que têm troca. Sem permissão ou sem troca no estado, o pedido é ignorado em silêncio.
// O parâmetro sai do endereço depois de lido: recarregar a página não abre de novo.
const TELAS_COM_SENHA = ['pronta', 'senha_recusada', 'recusado_sem_motivo'];
// Lido quando a tela assenta (não carregando, nem a leitura que falhou, que ainda pode abrir de novo) ou quando o
// endereço muda com a aba já aberta.
watch(
  [tela, () => route.query.acao],
  ([agora]) => {
    if (['carregando', 'nao_abriu'].includes(agora)) return;
    if (route.query.acao !== 'senha') return;
    if (canManage.value && TELAS_COM_SENHA.includes(agora)) {
      pedidaPeloEndereco.value = true;
      if (agora === 'pronta') senhaNovaAberta.value = true;
    }
    const { acao, ...resto } = route.query;
    router.replace({ query: resto });
  },
  { immediate: true }
);
const senhaVoluntaria = computed(
  () => tela.value === 'pronta' && senhaNovaAberta.value
);
// #3703 PR 4: a pronta com alerta. Recusa ou produto sem seguradora mudam o selo (o corpo diz o que fazer); nenhum
// produto muda a frase e troca o passo pelo PassoSemProduto. Todas recusando: o topo não diz que o agente cota.
const { comAlerta, semProduto, produtosQueCotam, cotaDeFato, recusaNoTopo } =
  useAlertasDaConexao();
// O nome que a conta deu ao agente; sem nome, "o Agente de Cotação". Nenhum texto fixa um nome.
const nome = computed(
  () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
);
// #3703 PR 2 — "{agente} parou de cotar" só quando ele estava cotando; agente pausado ou sem canal não volta a cotar
// com a senha nova, e a frase fala da conexão.
const cotando = computed(() => situacaoDoAgente.value === 'cotando');
// #3719 PR 3c — o agente em pausa pelo plano: o topo diz o mesmo da aba Agente ("{agente} está em pausa"), e o cartão
// do plano fica no lugar do passo.
const { pausadoPeloPlano } = usePlanoDaCotacao();
const pausaDoPlano = computed(
  () =>
    tela.value === 'pronta' && pausadoPeloPlano.value && Boolean(agente.value)
);

const frase = computed(() => {
  if (falha.value) return falha.value.frase;
  switch (tela.value) {
    case 'nao_abriu':
      return t(`${NS}.TOPO.NAO_ABRIU`);
    case 'primeira':
    case 'senha_primeira':
      return t(`${NS}.TOPO.PRIMEIRA`);
    case 'senha_recusada':
      return cotando.value
        ? t(`${NS}.TOPO.PAROU`, { agente: nome.value })
        : t(`${NS}.TOPO.PAROU_SEM_AGENTE`);
    case 'conferindo_senha':
      return t(`${NS}.TOPO.CONFERINDO_SENHA`);
    case 'conectando':
      return t(`${NS}.TOPO.CONECTANDO`);
    case 'pronta': {
      if (pausaDoPlano.value) {
        return t('INSURANCE.AGENTE_NOVO.PROBLEMA.FRASE.PAUSA', {
          agente: nome.value,
        });
      }
      if (semProduto.value) return t(`${NS}.ALERTA.SEM_PRODUTO.FRASE`);
      const n = produtosQueCotam.value;
      if (cotaDeFato.value) {
        // A mesma frase da aba Agente: trocar de aba não muda uma palavra do título.
        return t(
          'INSURANCE.AGENTE_NOVO.TOPO.COTANDO',
          { agente: nome.value, n },
          n
        );
      }
      // Sem o agente cotando, a frase não conta produto: o cartão abaixo diz quantos a corretora tem, e dois números
      // diferentes na mesma tela confundem.
      return t(`${NS}.TOPO.PRONTA`);
    }
    default:
      return t('INSURANCE.CASCA.CONEXAO_FRASE');
  }
});

const linha = computed(() => {
  if (falha.value?.linha) return falha.value.linha;
  if (falha.value) return [conexao.value?.external_account_label];
  if (['primeira', 'senha_primeira'].includes(tela.value)) {
    return [t(`${NS}.TOPO.PRIMEIRA_APOIO`)];
  }
  // A corretora, como no topo do Agente; o usuário mascarado fica no cartão "Sua conexão".
  if (
    ['conectando', 'pronta', 'senha_recusada', 'conferindo_senha'].includes(
      tela.value
    )
  ) {
    return [conexao.value?.external_account_label];
  }
  return [];
});

const selo = computed(() => {
  if (falha.value) return falha.value.selo;
  if (tela.value === 'conectando') {
    return { texto: t(`${NS}.SELO.CONECTANDO`), tom: 'neutro' };
  }
  if (tela.value === 'senha_recusada') {
    return { texto: t(`${NS}.SELO.PARADO`), tom: 'mal' };
  }
  if (tela.value === 'conferindo_senha') {
    return { texto: t(`${NS}.SELO.CONFERINDO`), tom: 'neutro' };
  }
  if (tela.value !== 'pronta') return null;
  if (pausaDoPlano.value) {
    return {
      texto: t('INSURANCE.AGENTE_NOVO.PROBLEMA.SELO.PAUSA'),
      tom: 'neutro',
    };
  }
  if (semProduto.value) {
    return { texto: t(`${NS}.ALERTA.SEM_PRODUTO.SELO`), tom: 'esp' };
  }
  if (comAlerta.value) {
    return cotaDeFato.value
      ? { texto: t(`${NS}.ALERTA.SELO.COTANDO`), tom: 'esp' }
      : { texto: t(`${NS}.ALERTA.SELO.PRONTO`), tom: 'esp' };
  }
  return cotaDeFato.value
    ? { texto: t(`${NS}.SELO.COTANDO`), tom: 'ok' }
    : { texto: t(`${NS}.SELO.PRONTO`), tom: 'ok' };
});

// O passo que falta para o agente cotar, com a conexão pronta.
const irParaOAgente = () =>
  router.push({
    name: 'autonomia_insurance_agent',
    query: { aba: 'agente' },
  });
const escolherCanal = () =>
  router.push({
    name: 'autonomia_agent_panel',
    params: { agentId: agente.value.id, tab: 'channels' },
  });

const passo = computed(() => {
  if (tela.value !== 'pronta' || semProduto.value) return null;
  const agenteNome = { agente: nome.value };
  switch (situacaoDoAgente.value) {
    case 'sem_agente':
      return {
        chave: 'sem-agente',
        titulo: t(`${NS}.PASSO.SEM_AGENTE.TITULO`),
        texto: t(`${NS}.PASSO.SEM_AGENTE.TEXTO`),
        botao: canManage.value
          ? t(`${NS}.PASSO.SEM_AGENTE.CRIAR`)
          : t(`${NS}.PASSO.VER_AGENTE`),
        acao: irParaOAgente,
      };
    case 'sem_canal':
      return {
        chave: 'sem-canal',
        titulo: t(`${NS}.PASSO.SEM_CANAL.TITULO`, agenteNome),
        texto: t(`${NS}.PASSO.SEM_CANAL.TEXTO`, agenteNome),
        botao: canManageAgents.value
          ? t(`${NS}.PASSO.SEM_CANAL.ESCOLHER`, agenteNome)
          : t(`${NS}.PASSO.VER_AGENTE`),
        acao: canManageAgents.value ? escolherCanal : irParaOAgente,
      };
    case 'pausado':
      return {
        chave: 'pausado',
        titulo: t(`${NS}.PASSO.PAUSADO.TITULO`, agenteNome),
        texto: t(`${NS}.PASSO.PAUSADO.TEXTO`),
        botao: t(`${NS}.PASSO.VER_AGENTE`),
        acao: irParaOAgente,
      };
    default:
      return null;
  }
});

// A senha nova foi aceita nesta visita: o aviso verde fica até a pessoa sair da página. Se ainda falta um passo para
// o agente cotar, o passo vem antes: é o que a pessoa precisa fazer agora. Com uma seguradora recusando (PR 4), o aviso
// dela vem no lugar, e é ele que confirma a senha nova (`senha-aceita`).
const senhaOk = computed(
  () => tela.value === 'pronta' && senhaAceita.value && !passo.value
);
</script>

<template>
  <TopoDaCotacao
    data-topo-da-conexao
    :data-tela="tela"
    :contexto="t('INSURANCE.CASCA.CONTEXTO')"
    :frase="frase"
    :linha="linha"
    :selo="selo"
    :carregando="tela === 'carregando' ? t(`${NS}.CARREGANDO`) : ''"
  >
    <!-- #3807: na pausa pelo plano com a senha recusada, o passo 2 do cartão ("Digitar a senha nova") traz a pessoa
    aqui; o campo fica logo abaixo do cartão, que toma o lugar do destaque. -->
    <template v-if="$slots.plano" #plano>
      <div class="flex flex-col gap-4">
        <slot
          name="plano"
          :na-conexao="true"
          :senha-abaixo="tela === 'senha_recusada'"
        />
        <SenhaNova
          v-if="tela === 'senha_recusada'"
          data-senha-na-pausa
          :agente="cotando ? nome : ''"
        />
      </div>
    </template>
    <template v-if="tela === 'nao_abriu'" #destaque>
      <div
        data-nao-abriu
        role="alert"
        class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
        >
          <span class="i-lucide-triangle-alert size-5" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.NAO_ABRIU.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.NAO_ABRIU.TEXTO`) }}
          </p>
          <div class="mt-1">
            <AgenteBotao data-abrir-de-novo tamanho="lg" @click="carregar">
              {{ t(`${NS}.NAO_ABRIU.ABRIR_DE_NOVO`) }}
            </AgenteBotao>
          </div>
          <div
            v-if="falhas > 1"
            data-nao-abriu-de-novo
            class="flex flex-col items-start gap-2 mt-1"
          >
            <p class="m-0 text-sm text-n-slate-11">
              {{ t(`${NS}.NAO_ABRIU.DE_NOVO`) }}
            </p>
            <AjudaDaCotacao motivo="NAO_ABRIU" />
          </div>
        </div>
      </div>
    </template>
    <template v-else-if="tela === 'senha_recusada'" #destaque>
      <SenhaNova :agente="cotando ? nome : ''" />
    </template>
    <template v-else-if="falha" #destaque>
      <DestaqueDaFalha />
    </template>
    <template v-else-if="senhaVoluntaria" #destaque>
      <SenhaNova
        data-senha-voluntaria
        neutro
        :titulo="t(`${NS}.FALHA.SENHA_NOVA.TITULO`)"
        :texto="t(`${NS}.FALHA.SENHA_NOVA.TEXTO`)"
        @cancelar="senhaNovaAberta = false"
      />
    </template>
    <template v-else-if="tela === 'pronta' && semProduto" #destaque>
      <PassoSemProduto />
    </template>
    <template v-else-if="passo" #destaque>
      <div
        data-passo-do-agente
        :data-passo="passo.chave"
        class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-blue-3 text-n-blue-11"
        >
          <span class="i-lucide-arrow-right size-5 rtl:rotate-180" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">{{ passo.titulo }}</p>
          <p class="m-0 text-sm text-n-slate-11">{{ passo.texto }}</p>
          <div class="mt-1">
            <AgenteBotao data-passo-botao tamanho="lg" @click="passo.acao">
              {{ passo.botao }}
            </AgenteBotao>
          </div>
        </div>
      </div>
    </template>
    <template v-else-if="tela === 'pronta' && recusaNoTopo" #destaque>
      <AvisoDeRecusa no-topo :senha-aceita="senhaAceita" />
    </template>
    <template v-else-if="senhaOk" #destaque>
      <div
        data-senha-ok
        role="status"
        class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-teal-3 text-n-teal-11"
        >
          <span class="i-lucide-check size-5" />
        </span>
        <div class="flex flex-col gap-1 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{
              cotando
                ? t(`${NS}.SENHA.OK.TITULO`, { agente: nome })
                : t(`${NS}.SENHA.OK.TITULO_SEM_AGENTE`)
            }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.SENHA.OK.TEXTO`) }}
          </p>
        </div>
      </div>
    </template>
  </TopoDaCotacao>
</template>
