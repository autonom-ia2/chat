<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import DadosDaCorretoraForm from '../DadosDaCorretoraForm.vue';
import { erroDoContratado } from '../../utils/contratado';

// #3518 — a gaveta que altera uma escolha da Lia (o "Alterar" de cada linha de CotacaoNaPagina): `corretora` (o nome
// e a apresentação), `jeito` ou `horario`. O mesmo formulário do agente contratado (DadosDaCorretoraForm, modo
// editar), gravado pelo PATCH da Cotação (`updateQuoteAgent`): o nome e a apresentação da corretora vão como estão
// guardados quando a parte não os mostra; o jeito e o horário só vão na parte deles, e o servidor mantém o resto. A
// recusa (422) volta para o campo que o servidor apontou. `atualizado` leva o agente novo (`payload`) para quem abriu
// reler a tela.
const props = defineProps({
  cotacao: { type: Object, default: () => ({}) },
  nome: { type: String, required: true },
  parte: {
    type: String,
    default: 'corretora',
    validator: v => ['corretora', 'jeito', 'horario'].includes(v),
  },
});

const emit = defineEmits(['fechar', 'atualizado']);

const { t } = useI18n();
const formulario = ref(null);
const salvando = ref(false);
const erro = ref(null);

const TITULO = {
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

// Esc e o clique fora não fecham com o que a pessoa mudou, nem enquanto salva (o X continua fechando).
const podeFechar = () => !salvando.value && !formulario.value?.temMudanca();
</script>

<template>
  <AgenteGaveta
    :titulo="t(TITULO[parte])"
    :pode-fechar="podeFechar"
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
    <DadosDaCorretoraForm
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
