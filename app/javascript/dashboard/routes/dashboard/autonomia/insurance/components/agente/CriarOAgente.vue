<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import AgenteGaveta from '../../../agentes/components/AgenteGaveta.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import DadosDaCorretoraForm from '../../../agentes/components/DadosDaCorretoraForm.vue';
import { erroDoContratado } from '../../../agentes/utils/contratado';
import PedirAjudaAEquipe from '../../../../settings/inbox/canais/conectar/PedirAjudaAEquipe.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { useCriarOAgente } from './useCriarOAgente';

// #3704 PR 2 (decisão 2) — criar o Agente de Cotação sem sair da aba, na gaveta com o formulário de sempre
// (DadosDaCorretoraForm, modo contratar). Cada resposta do servidor tem um caminho:
//   201 — criado: a aba mostra o agente e o passo seguinte, escolher onde ele atende (o #3781 traz a gaveta para cá);
//   409 — já existia: a gaveta fecha, a aba mostra o agente que existe e avisa que o que foi escrito não foi usado;
//   422 — o campo recusado ganha a marca e o foco (o formulário já faz isso com `erro`);
//   sem resposta, 429 ou 5xx sem diagnóstico (um 504 do proxy pode ter criado) — não dá para saber se criou: tentar
//   de novo é seguro, porque o 409 mostra o que existe;
//   500 `configuracao_invalida` e os outros 4xx — nada foi criado, e tentar de novo não resolve; o caminho é o suporte.
// O suporte é o e-mail pronto para a equipe (PedirAjudaAEquipe, o mesmo dos Canais): a gaveta fica aberta, com o que foi
// escrito. Sem o endereço da equipe na instalação, a Central de Ajuda abre numa aba nova: a gaveta também fica. Sair
// com algo escrito (X, Esc, clique fora) pergunta antes.
// O que a pessoa escreveu fica na gaveta em todos os erros. O SemAgente a monta com `criando` (useCriarOAgente).
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const NS = 'INSURANCE.AGENTE_CRIAR.GAVETA';
const canManageAgents = useCanManage('autonomia_manage');
const { agente, carregar } = useAgenteDaCotacao();
const { criando, chegou, marcarExistente } = useCriarOAgente();

const globalConfig = useMapGetter('globalConfig/get');
const temEmailDaEquipe = computed(
  () => !!globalConfig.value?.whatsappConnectionHelpEmail?.trim()
);
const abrirCentral = () => {
  const { href } = router.resolve({
    name: 'central_de_ajuda',
    params: { accountId: route.params.accountId },
  });
  window.open(href, '_blank', 'noopener');
};

const formulario = ref(null);
const aviso = ref(null);
const salvando = ref(false);
// A recusa de um campo (422), no formato do formulário: { campo, texto, code }.
const erro = ref(null);
// 'rede' | 'nosso' | null: o aviso no alto da gaveta.
const falhou = ref(null);
// Quantas vezes seguidas a rede falhou: na segunda, o aviso oferece o suporte.
const falhasDeRede = ref(0);

const tipoDaFalha = falha => {
  const status = falha?.response?.status;
  if (status === 409) return 'existia';
  if (status === 422) return 'campo';
  if (!status || status === 429) return 'rede';
  if (status >= 500 && falha.response.data?.error !== 'configuracao_invalida')
    return 'rede';
  return 'nosso';
};

// O aviso aparece no alto da gaveta; quem estava no botão lá embaixo é levado até ele.
const mostrarAviso = async tipo => {
  falhou.value = tipo;
  await nextTick();
  aviso.value?.scrollIntoView?.({ block: 'nearest' });
  aviso.value?.focus?.();
};

// Fechar com algo escrito pergunta antes ("Sair sem criar?"); enquanto cria, não fecha.
const perguntandoSair = ref(false);
const pergunta = ref(null);
const podeFechar = () => {
  if (salvando.value) return false;
  if (!formulario.value?.temMudanca()) return true;
  perguntandoSair.value = true;
  nextTick(() => pergunta.value?.focus?.());
  return false;
};
const fechar = () => {
  if (salvando.value) return;
  criando.value = false;
};
// Continuar escrevendo: a pergunta sai e o foco volta ao primeiro campo, para o teclado e o leitor de tela seguirem dali.
const conteudo = ref(null);
const continuar = async () => {
  perguntandoSair.value = false;
  await nextTick();
  conteudo.value?.querySelector('input, textarea')?.focus();
};

// Criado: a aba passa a mostrar o agente, e o próximo passo (escolher onde ele atende) aparece nela mesma. Não leva à
// página do agente: ela depende do módulo Agentes ligado na conta, e sem ele a pessoa cairia no início do painel.
const criado = payload => {
  chegou(payload);
  const nome = { name: payload.name };
  useAlert(
    canManageAgents.value
      ? t('INSURANCE.AGENT.CREATE.FEITO', nome)
      : t('INSURANCE.AGENT.CREATE.FEITO_SEM_CANAL', nome)
  );
};

const criar = async campos => {
  if (salvando.value) return;
  salvando.value = true;
  erro.value = null;
  falhou.value = null;
  try {
    const { data } = await AutonomiaInsuranceAPI.createQuoteAgent(campos);
    falhasDeRede.value = 0;
    if (data?.payload) criado(data.payload);
    else mostrarAviso('nosso');
  } catch (falha) {
    const tipo = tipoDaFalha(falha);
    if (tipo === 'existia') {
      const existente = falha.response.data?.payload;
      if (existente) chegou(existente, { existia: true });
      else {
        // Sem o agente na resposta, a aba o lê de novo, e o aviso de que o escrito não foi usado continua valendo.
        criando.value = false;
        await carregar();
        if (agente.value) marcarExistente();
      }
    } else if (tipo === 'campo') {
      falhasDeRede.value = 0;
      erro.value = erroDoContratado(t, falha);
    } else if (tipo === 'rede') {
      falhasDeRede.value += 1;
      mostrarAviso('rede');
    } else {
      falhasDeRede.value = 0;
      mostrarAviso('nosso');
    }
  } finally {
    salvando.value = false;
  }
};
</script>

<template>
  <AgenteGaveta
    :titulo="t(`${NS}.TITULO`)"
    :pode-fechar="podeFechar"
    guarda-no-x
    @fechar="fechar"
  >
    <div ref="conteudo" class="flex flex-col gap-5">
      <div
        v-if="perguntandoSair"
        ref="pergunta"
        data-sair-sem-criar
        role="alertdialog"
        aria-labelledby="sair-sem-criar-titulo"
        tabindex="-1"
        class="flex flex-col gap-3 p-4 outline-none rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 focus-visible:ring-2 focus-visible:ring-n-amber-9"
      >
        <p
          id="sair-sem-criar-titulo"
          class="m-0 text-base font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.SAIR.TITULO`) }}
        </p>
        <div class="flex flex-wrap gap-3">
          <AgenteBotao
            data-continuar-escrevendo
            tamanho="lg"
            @click="continuar"
          >
            {{ t(`${NS}.SAIR.CONTINUAR`) }}
          </AgenteBotao>
          <AgenteBotao
            data-sair
            variante="contorno"
            tamanho="lg"
            @click="fechar"
          >
            {{ t(`${NS}.SAIR.SAIR`) }}
          </AgenteBotao>
        </div>
      </div>
      <div
        v-if="falhou"
        ref="aviso"
        :data-criar-falhou="falhou"
        role="alert"
        tabindex="-1"
        class="flex items-start gap-3 p-4 outline-none rounded-xl ring-1 ring-inset focus-visible:ring-2"
        :class="
          falhou === 'rede'
            ? 'bg-n-amber-2 ring-n-amber-6 focus-visible:ring-n-amber-9'
            : 'bg-n-ruby-2 ring-n-ruby-6 focus-visible:ring-n-ruby-9'
        "
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center text-white rounded-full shrink-0 size-7"
          :class="falhou === 'rede' ? 'bg-n-amber-9' : 'bg-n-ruby-9'"
        >
          <span class="i-lucide-triangle-alert size-4" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{
              falhou === 'rede'
                ? t(`${NS}.REDE.TITULO`)
                : t(`${NS}.NOSSO.TITULO`)
            }}
          </p>
          <p class="m-0 text-sm text-n-slate-12">
            <template v-if="falhou === 'rede'">
              {{ t(`${NS}.REDE.TEXTO`) }}
            </template>
            <template v-else-if="temEmailDaEquipe">
              {{ t(`${NS}.NOSSO.TEXTO`) }}
            </template>
            <template v-else>{{ t(`${NS}.NOSSO.TEXTO_CENTRAL`) }}</template>
          </p>
          <div
            v-if="falhou === 'rede' && falhasDeRede > 1"
            data-rede-de-novo
            class="flex flex-col items-start gap-2 mt-1"
          >
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.REDE.DE_NOVO`) }}
            </p>
            <PedirAjudaAEquipe
              v-if="temEmailDaEquipe"
              motivo="REDE"
              :prefixo="`${NS}.PEDIDO`"
              :rotulo="t(`${NS}.AJUDA`)"
            />
            <AgenteBotao
              v-else
              data-abrir-central
              variante="contorno"
              tamanho="lg"
              @click="abrirCentral"
            >
              <span class="i-lucide-external-link size-4" aria-hidden="true" />
              {{ t(`${NS}.CENTRAL`) }}
            </AgenteBotao>
          </div>
          <div v-if="falhou === 'nosso'" class="mt-1">
            <PedirAjudaAEquipe
              v-if="temEmailDaEquipe"
              motivo="NOSSO"
              principal
              :prefixo="`${NS}.PEDIDO`"
              :rotulo="t(`${NS}.AJUDA`)"
            />
            <AgenteBotao
              v-else
              data-abrir-central
              tamanho="lg"
              @click="abrirCentral"
            >
              <span class="i-lucide-external-link size-4" aria-hidden="true" />
              {{ t(`${NS}.CENTRAL`) }}
            </AgenteBotao>
          </div>
        </div>
      </div>
      <DadosDaCorretoraForm
        ref="formulario"
        modo="contratar"
        :inicial="{ nomeAgente: t('INSURANCE.AGENT.CREATE.NOME_SUGERIDO') }"
        :passo="t(`${NS}.SUB`)"
        :acao="t(`${NS}.ENVIAR`)"
        :ocupado="salvando"
        :erro="erro"
        @enviar="criar"
      />
    </div>
    <template #rodape>
      <AgenteBotao
        data-criar-enviar
        tamanho="xl"
        bloco
        :variante="falhou === 'nosso' ? 'contorno' : 'primario'"
        :carregando="salvando"
        :rotulo-carregando="t(`${NS}.ENVIANDO`)"
        @click="formulario?.enviar()"
      >
        {{ t(`${NS}.ENVIAR`) }}
      </AgenteBotao>
    </template>
  </AgenteGaveta>
</template>
