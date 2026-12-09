<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import DadosDaCorretoraForm from '../DadosDaCorretoraForm.vue';
import { FORMULARIOS_DO_ACESSO } from './formulariosDoAcesso';
import { descritorDe } from '../../constants/contratados';
import { erroDoContratado } from '../../utils/contratado';

// #3211 (Tarefa 28) — a gaveta do agente contratado (GAVETA.CONTRATADO), com uma de duas partes:
// - `acesso`: o acesso ao fornecedor (passo 2), a que abre por `?gaveta=contratado` logo depois do Contratar. #3273: o
//   formulário vem do jeito de acesso do descritor do modelo (FORMULARIOS_DO_ACESSO; a Universal é o login e a senha
//   do portal, AcessoDaSeguradoraForm);
// - #3505: `falar`, do bloco "Nome e jeito de falar" da página: o nome do agente, o nome e a apresentação da corretora
//   e o jeito de atender (com só o "Salvar" `xl bloco`);
// - #3505: `horario` (o horário da equipe), do bloco "Quando passa para a equipe". Os nomes e a apresentação vão como
//   estão (o servidor confere os três juntos).
// `atualizado` pede à página que releia o agente (os blocos da página e o estado do acesso).
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  parte: {
    type: String,
    default: 'acesso',
    validator: v => ['acesso', 'falar', 'horario'].includes(v),
  },
  emConfiguracao: { type: Boolean, default: false },
  // #3574: a recusa que trouxe a pessoa até aqui ({ campo, texto }), para a gaveta já abrir com o campo marcado.
  erroInicial: { type: Object, default: null },
});

const emit = defineEmits(['fechar', 'escolherCanal', 'atualizado']);

const { t } = useI18n();
const formulario = ref(null);
const salvando = ref(false);
const erro = ref(props.erroInicial);

const dados = computed(() => props.agente.contratado || {});
const formularioDoAcesso = computed(
  () => FORMULARIOS_DO_ACESSO[descritorDe(dados.value.modelo)?.acesso]
);
const TITULO = {
  falar: 'AGENTS.JORNADA.PAGINA.BLOCO_JEITO.TITULO',
  horario: 'AGENTS.CONTRATADOS.HORARIO.ROTULO',
};
const FEITO = {
  falar: 'AGENTS.CONTRATADOS.PAGINA.FALAR_FEITO',
  horario: 'AGENTS.CONTRATADOS.HORARIO.FEITO',
};
const inicial = computed(() => ({
  nomeAgente: dados.value.nome_agente || '',
  nomeCorretora: dados.value.nome_corretora || '',
  sobreCorretora: dados.value.sobre_corretora || '',
  horarioEquipe: dados.value.horario_equipe,
  comportamento: dados.value.comportamento,
}));

const salvar = async campos => {
  if (salvando.value) return;
  salvando.value = true;
  erro.value = null;
  try {
    // O servidor confere os três nomes juntos: o que a parte não mostra vai como está guardado.
    await ContratadosAPI.salvarDados(props.agente.id, {
      nomeAgente: dados.value.nome_agente,
      nomeCorretora: inicial.value.nomeCorretora,
      sobreCorretora: inicial.value.sobreCorretora,
      ...campos,
    });
  } catch (falha) {
    erro.value = erroDoContratado(t, falha);
    salvando.value = false;
    return;
  }
  salvando.value = false;
  // O nome que acabou de ser salvo, não o de antes.
  useAlert(t(FEITO[props.parte], { nome: campos.nomeAgente || props.nome }));
  emit('atualizado');
  emit('fechar');
};

// Esc e o clique fora não fecham com o que a pessoa mudou, nem enquanto salva (o X continua fechando).
const podeFechar = () => !salvando.value && !formulario.value?.temMudanca();
</script>

<template>
  <component
    :is="formularioDoAcesso"
    v-if="parte === 'acesso'"
    :agente="agente"
    :nome="nome"
    :em-configuracao="emConfiguracao"
    @fechar="emit('fechar')"
    @escolher-canal="emit('escolherCanal')"
    @conferido="emit('atualizado')"
  />
  <AgenteGaveta
    v-else
    :titulo="t(TITULO[parte])"
    :pode-fechar="podeFechar"
    @fechar="emit('fechar')"
  >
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
        data-salvar-corretora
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
