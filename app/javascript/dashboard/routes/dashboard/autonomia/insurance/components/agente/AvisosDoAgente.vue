<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';

// #3704 PR 4 (decisão 5) — o topo mostra um problema só; os outros aparecem aqui, no começo do corpo, cada um com o
// caminho dele. E, com a conexão parada e o agente atendendo, o que ele faz com o cliente enquanto isso (a mesma
// regra do servidor: diz que não consegue cotar agora e oferece alguém da equipe). Em pausa ou sem canal, essa frase
// seria falsa (ele não fala com ninguém), e não aparece.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const NS = 'INSURANCE.AGENTE_NOVO.PROBLEMA';
const { estado, nome, problemas, situacaoConexao } = useAgenteDaCotacao();
// Logo depois do OK na pausa com a senha recusada, a faixa "Pronto" já diz que o agente conversa e ainda não cota
// (#3807). Com outro problema na conexão, ela não diz, e o aviso fica.
const { voltou, plano, pausadoPeloPlano, bloqueada } = usePlanoDaCotacao();
const prontoJaDiz = computed(
  () => voltou.value && Boolean(plano.value?.senha_recusada)
);
// Na pausa pelo plano com a senha recusada, quem administra (`pode_mudar`, do servidor) tem os dois passos no cartão do
// topo, o da senha incluído. Suspensa, o topo é o aviso da suspensão, sem cartão: o aviso amarelo fica.
const senhaNoCartao = computed(
  () =>
    !bloqueada.value &&
    pausadoPeloPlano.value &&
    Boolean(plano.value?.senha_recusada) &&
    plano.value?.pode_mudar === true
);
const canManage = useCanManage('insurance_manage');
const canManageAgents = useCanManage('autonomia_manage');

// O "além disso" da conexão diz o que destrava a cotação: a senha, um passo na Conexão, ou só esperar. O botão usa o
// rótulo da causa ("Digitar a senha nova"), e quem só vê tem "Ver na Conexão com o Aggilizador".
const SENHA = ['senha'];
const PRECISA_DE_ACAO = ['sem_conexao', 'vagas', 'recusou'];
const ROTULO_DA_CAUSA = ['sem_conexao', 'senha', 'vagas', 'recusou'];
const textoDoAlem = (conexao, pausado) => {
  const quando = pausado ? 'PAUSA' : 'SEM_CANAL';
  if (SENHA.includes(conexao)) return `SENHA_${quando}`;
  if (conexao === 'bloqueado') return `BLOQUEADO_${quando}`;
  if (PRECISA_DE_ACAO.includes(conexao)) return `ACAO_${quando}`;
  return pausado ? 'CONEXAO_PAUSA' : 'CONEXAO_SEM_CANAL';
};
// "O Aggilizador não aceita…" vira "o Aggilizador não aceita…" depois de "Além disso,".
const minuscula = texto => texto.charAt(0).toLowerCase() + texto.slice(1);

const TITULO_DA_CONEXAO = {
  sem_conexao: 'SEM_CONEXAO',
  conectando: 'CONECTANDO',
  senha: 'SENHA',
  vagas: 'VAGAS',
  recusou: 'RECUSOU',
  caiu: 'CAIU',
  fora: 'FORA',
  bloqueado: 'BLOQUEADO',
  suporte: 'SUPORTE',
};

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

const avisos = computed(() => {
  const com = { agente: nome.value };
  const lista = [];
  const conexao = situacaoConexao.value;
  // Atendendo e sem cotar (conexão parada ou sem produto): o que ele faz com o cliente que pede cotação.
  if (
    estado.value === 'conexao' &&
    conexao !== 'nao_lida' &&
    !prontoJaDiz.value
  ) {
    lista.push({
      chave: 'enquanto',
      tom: 'azul',
      titulo: t(`${NS}.ENQUANTO.TITULO`, com),
      texto: t(`${NS}.ENQUANTO.TEXTO`, com),
    });
  }
  if (estado.value === 'sem_produto') {
    lista.push({
      chave: 'enquanto',
      tom: 'azul',
      titulo: t(`${NS}.ENQUANTO.TITULO`, com),
      texto: t(`${NS}.ENQUANTO.TEXTO_SEM_PRODUTO`, com),
    });
  }
  const antesDaConexao = ['sem_canal', 'pausado'].includes(estado.value);
  // Sem canal e sem o Aggilizador, o próprio topo já diz os dois passos (só para quem pode escolher o canal; quem só
  // vê lê no topo só o canal, e o Aggilizador fica no aviso).
  const jaNoTopo =
    estado.value === 'sem_canal' &&
    conexao === 'sem_conexao' &&
    canManageAgents.value;
  // Cotação suspensa e plataforma barrada pelo Aggilizador: o topo já diz que não cota e com quem falar.
  if (
    antesDaConexao &&
    problemas.value.includes('conexao') &&
    TITULO_DA_CONEXAO[conexao] &&
    !jaNoTopo &&
    !(bloqueada.value && conexao === 'bloqueado') &&
    !(SENHA.includes(conexao) && senhaNoCartao.value)
  ) {
    lista.push({
      chave: `conexao-${conexao}`,
      tom: 'ambar',
      titulo: t(`${NS}.ALEM.CONEXAO`, {
        problema: minuscula(
          t(`${NS}.CONEXAO.${TITULO_DA_CONEXAO[conexao]}.TITULO`)
        ),
      }),
      texto: t(
        `${NS}.ALEM.${textoDoAlem(conexao, estado.value === 'pausado')}`,
        com
      ),
      botao:
        canManage.value && ROTULO_DA_CAUSA.includes(conexao)
          ? t(`${NS}.CONEXAO.${TITULO_DA_CONEXAO[conexao]}.BOTAO`)
          : t(`${NS}.ALEM.VER_CONEXAO`),
      acao: irParaConexao,
    });
  }
  if (
    estado.value !== 'sem_produto' &&
    problemas.value.includes('sem_produto')
  ) {
    lista.push({
      chave: 'sem-produto',
      tom: 'ambar',
      titulo: t(`${NS}.ALEM.SEM_PRODUTO`, com),
      texto: t(`${NS}.ALEM.SEM_PRODUTO_TEXTO`),
      botao: t(`${NS}.AJUDA`),
      acao: pedirAjuda,
    });
  }
  return lista;
});

const FUNDO = {
  azul: 'bg-n-blue-2 ring-n-blue-6',
  ambar: 'bg-n-amber-2 ring-n-amber-6',
};
const ICONE = {
  azul: 'i-lucide-info text-n-blue-11',
  ambar: 'i-lucide-triangle-alert text-n-amber-11',
};
</script>

<template>
  <div v-if="avisos.length" data-avisos-do-agente class="flex flex-col gap-3">
    <div
      v-for="aviso in avisos"
      :key="aviso.chave"
      data-aviso-do-agente
      :data-aviso="aviso.chave"
      class="flex items-start gap-3 p-4 rounded-2xl ring-1 ring-inset"
      :class="FUNDO[aviso.tom]"
    >
      <span
        class="size-5 mt-0.5 shrink-0"
        :class="ICONE[aviso.tom]"
        aria-hidden="true"
      />
      <div class="flex flex-col min-w-0 gap-1">
        <p class="m-0 text-sm font-semibold text-n-slate-12">
          {{ aviso.titulo }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">{{ aviso.texto }}</p>
        <AgenteBotao
          v-if="aviso.botao"
          data-aviso-botao
          variante="contorno"
          class="self-start mt-2"
          @click="aviso.acao"
        >
          {{ aviso.botao }}
        </AgenteBotao>
      </div>
    </div>
  </div>
</template>
