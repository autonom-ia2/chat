<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import DadosDaCorretoraForm from '../DadosDaCorretoraForm.vue';
import PerguntasEmBlocos from '../criar/PerguntasEmBlocos.vue';
import { erroDoContratado } from '../../utils/contratado';
import {
  RAMO_DAS_PERGUNTAS,
  idsLigados,
  itensDaLia,
} from '../../utils/perguntasDaLia';

// #3518 — a gaveta que altera uma escolha da Lia (o "Alterar" de cada linha de CotacaoNaPagina): `corretora` (o nome
// e a apresentação), `jeito` ou `horario`. O mesmo formulário do agente contratado (DadosDaCorretoraForm, modo
// editar), gravado pelo PATCH da Cotação (`updateQuoteAgent`): cada parte manda só o que mostra, e o servidor mantém o
// resto como está guardado (`QuoteAgent::DadosDaCorretora`). A
// recusa (422) volta para o campo que o servidor apontou. `atualizado` leva o agente novo (`payload`) para quem abriu
// reler a tela; o segundo argumento `{ relido: true }` diz que nada foi gravado (a gaveta só releu depois de uma recusa).
// #3504 PR 4 — `perguntas`: o que a Lia pergunta, na PerguntasEmBlocos em modo catálogo (o mínimo com cadeado, as
// demais para ligar). Cada toque grava na hora (sem botão de salvar, como nos agentes prontos): a lista nova sai como os
// ids ligados, e a gaveta fica aberta. A recusa aparece no topo e a lista volta a ser a do servidor.
const props = defineProps({
  cotacao: { type: Object, default: () => ({}) },
  nome: { type: String, required: true },
  parte: {
    type: String,
    default: 'corretora',
    validator: v => ['corretora', 'jeito', 'horario', 'perguntas'].includes(v),
  },
});

const emit = defineEmits(['fechar', 'atualizado']);

const { t } = useI18n();
const formulario = ref(null);
const salvando = ref(false);
const erro = ref(null);

const TITULO = {
  perguntas: 'AGENTS.COTACAO.PERGUNTAS.TITULO',
  corretora: 'AGENTS.CONTRATADOS.CORRETORA.TITULO',
  jeito: 'AGENTS.CONTRATADOS.JEITO.ROTULO',
  horario: 'AGENTS.CONTRATADOS.HORARIO.ROTULO',
};
const FEITO = {
  corretora: 'AGENTS.CONTRATADOS.CORRETORA.FEITO',
  jeito: 'AGENTS.CONTRATADOS.JEITO.FEITO',
  horario: 'AGENTS.CONTRATADOS.HORARIO.FEITO',
};
const inicial = computed(() => ({
  nomeCorretora: props.cotacao?.nome_corretora || '',
  sobreCorretora: props.cotacao?.sobre_corretora || '',
  horarioEquipe: props.cotacao?.horario_equipe,
  comportamento: props.cotacao?.comportamento,
}));

// A Lia de antes do #3518 tem o horário só em texto: a gaveta do horário mostra o que está escrito, para a pessoa não
// salvar sem ver os dias do padrão (seg. a sex., 09:00 às 18:00) no lugar do horário que ela tinha.
const horarioEmTexto = computed(() =>
  props.parte === 'horario' && !props.cotacao?.horario_equipe?.length
    ? (props.cotacao?.horario || '').trim()
    : ''
);

const salvar = async campos => {
  if (salvando.value) return;
  salvando.value = true;
  erro.value = null;
  let agente;
  try {
    ({
      data: { payload: agente },
    } = await AutonomiaInsuranceAPI.updateQuoteAgent(campos));
  } catch (falha) {
    erro.value = erroDoContratado(t, falha);
    salvando.value = false;
    return;
  }
  salvando.value = false;
  useAlert(t(FEITO[props.parte], { nome: props.nome }));
  emit('atualizado', agente);
  emit('fechar');
};

const perguntas = ref(
  itensDaLia(t, props.cotacao?.perguntas?.[RAMO_DAS_PERGUNTAS])
);
const blocos = ref(null);
const SEM_PERMISSAO = [401, 403];
const textoDaFalha = falha =>
  SEM_PERMISSAO.includes(falha?.response?.status)
    ? t('AGENTS.COTACAO.PERGUNTAS.ERRO_PERMISSAO', { nome: props.nome })
    : t('AGENTS.COTACAO.PERGUNTAS.ERRO_GRAVAR');
// #3574: a lista mudou no servidor. A gaveta relê e diz isso (aviso, em âmbar); se a releitura falha, o aviso dá o
// botão de carregar de novo e a lista fica só para ler, porque tocar na pergunta voltaria com a mesma recusa. Na
// segunda falha, o texto diz o que fazer além de tentar de novo; sem permissão, o botão não adiantaria e não aparece,
// e a lista continua só para ler (`travada`): a antiga voltaria com a mesma recusa.
const relerPerguntas = async (deNovo = false) => {
  try {
    const {
      data: { payload: agente },
    } = await AutonomiaInsuranceAPI.getQuoteAgent();
    perguntas.value = itensDaLia(
      t,
      agente?.cotacao?.perguntas?.[RAMO_DAS_PERGUNTAS]
    );
    erro.value = { texto: t('AGENTS.COTACAO.PERGUNTAS.ERRO'), aviso: true };
    emit('atualizado', agente, { relido: true });
  } catch (falha) {
    erro.value = SEM_PERMISSAO.includes(falha?.response?.status)
      ? { texto: textoDaFalha(falha), travada: true }
      : {
          texto: t(
            deNovo
              ? 'AGENTS.COTACAO.PERGUNTAS.ERRO_RELER_DE_NOVO'
              : 'AGENTS.COTACAO.PERGUNTAS.ERRO_RELER'
          ),
          reler: true,
          travada: true,
        };
  }
  useAlert(erro.value.texto);
};
const carregarDeNovo = async () => {
  if (salvando.value) return;
  salvando.value = true;
  await relerPerguntas(true);
  salvando.value = false;
};
const mudarPerguntas = async (lista, aoGravar) => {
  salvando.value = true;
  erro.value = null;
  try {
    const {
      data: { payload: agente },
    } = await AutonomiaInsuranceAPI.updateQuoteAgent({
      perguntas: { [RAMO_DAS_PERGUNTAS]: idsLigados(lista) },
    });
    perguntas.value = itensDaLia(
      t,
      agente?.cotacao?.perguntas?.[RAMO_DAS_PERGUNTAS]
    );
    aoGravar();
    emit('atualizado', agente);
  } catch (falha) {
    // A recusa de uma pergunta (o catálogo mudou com a gaveta aberta) não se resolve tentando de novo: a gaveta relê a
    // lista do servidor e diz o que houve, com um aviso só (#3574).
    if (falha?.response?.data?.code === 'perguntas') {
      await relerPerguntas();
      return;
    }
    // O interruptor volta sozinho: o texto diz isso, e o aviso flutuante aparece em qualquer ponto da rolagem.
    erro.value = { texto: textoDaFalha(falha) };
    useAlert(erro.value.texto);
  } finally {
    salvando.value = false;
  }
};

// Esc e o clique fora não fecham com o que a pessoa mudou, nem enquanto salva (o X continua fechando). Nas perguntas,
// o toque que ainda vai sair também segura a gaveta.
const podeFechar = () =>
  !salvando.value && !formulario.value?.temMudanca() && !blocos.value?.pendente;
</script>

<template>
  <AgenteGaveta
    :titulo="t(TITULO[parte], { nome })"
    :pode-fechar="podeFechar"
    :guarda-no-x="parte === 'perguntas'"
    @fechar="emit('fechar')"
  >
    <p
      v-if="horarioEmTexto"
      data-horario-de-antes
      class="flex items-start gap-2 p-3 m-0 mb-5 text-sm rounded-xl bg-n-amber-2 text-n-slate-12"
    >
      <span
        class="i-lucide-info mt-0.5 size-4 shrink-0 text-n-amber-11"
        aria-hidden="true"
      />
      {{
        t('AGENTS.COTACAO.PAGINA.HORARIO_DE_ANTES', { horario: horarioEmTexto })
      }}
    </p>
    <template v-if="parte === 'perguntas'">
      <p class="m-0 mb-4 text-sm text-n-slate-11">
        {{ t('AGENTS.COTACAO.PERGUNTAS.NOTA', { nome }) }}
      </p>
      <div
        v-if="erro"
        data-erro-perguntas
        role="alert"
        class="flex flex-col items-start gap-3 p-3 mb-4 text-sm rounded-xl"
        :class="
          erro.aviso
            ? 'bg-n-amber-2 text-n-slate-12'
            : 'bg-n-ruby-2 text-n-ruby-11'
        "
      >
        <p class="flex items-start gap-2 m-0">
          <span
            v-if="erro.aviso"
            class="i-lucide-info mt-0.5 size-4 shrink-0 text-n-amber-11"
            aria-hidden="true"
          />
          {{ erro.texto }}
        </p>
        <AgenteBotao
          v-if="erro.reler"
          data-carregar-perguntas
          variante="contorno"
          :carregando="salvando"
          @click="carregarDeNovo"
        >
          {{ t('AGENTS.COTACAO.PERGUNTAS.CARREGAR_DE_NOVO') }}
        </AgenteBotao>
      </div>
      <PerguntasEmBlocos
        ref="blocos"
        catalogo
        :pode-mudar="!erro?.travada"
        :itens="perguntas"
        :nome="nome"
        rotulo-incluir=""
        :gravando="salvando"
        @mudar="mudarPerguntas"
      />
    </template>
    <DadosDaCorretoraForm
      v-else
      ref="formulario"
      modo="editar"
      :parte="parte"
      :inicial="inicial"
      :nome="nome"
      :ocupado="salvando"
      :erro="erro"
      @enviar="salvar"
    />
    <template #rodape>
      <AgenteBotao
        v-if="parte === 'perguntas'"
        data-perguntas-pronto
        tamanho="xl"
        bloco
        :carregando="salvando"
        @click="emit('fechar')"
      >
        {{ t('AGENTS.COTACAO.PERGUNTAS.PRONTO') }}
      </AgenteBotao>
      <AgenteBotao
        v-else
        data-salvar-cotacao
        tamanho="xl"
        bloco
        :carregando="salvando"
        @click="formulario?.enviar()"
      >
        {{ t('AGENTS.CONTRATADOS.CORRETORA.SALVAR') }}
      </AgenteBotao>
    </template>
  </AgenteGaveta>
</template>
