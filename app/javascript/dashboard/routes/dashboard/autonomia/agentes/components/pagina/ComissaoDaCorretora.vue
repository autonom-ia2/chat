<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import CampoErro from '../CampoErro.vue';
import { erroDoContratado, opcoesDaComissao } from '../../utils/contratado';

// #3273 (T18) — a comissão da corretora depois do acesso conferido: só o administrador a vê e a troca (o servidor só
// a devolve para ele). Escolher outra opção já grava (PATCH .../acesso_da_seguradora, sem chamar o fornecedor); deu
// certo, uma linha diz o que ficou; recusado (422), a escolha volta para a gravada e o motivo aparece embaixo; sem
// resposta, relê o acesso (`sincronizar`).
const props = defineProps({
  agenteId: { type: Number, required: true },
  // O percentual gravado (`comissao_percentual` do acesso).
  percentual: { type: Number, required: true },
  // `{ minima, maxima }` em pontos percentuais.
  faixa: { type: Object, required: true },
  // O prefixo dos textos do modelo no i18n (`<prefixo>.ACESSO.COMISSAO.*`).
  prefixo: { type: String, required: true },
});

const emit = defineEmits(['salva']);

const { t } = useI18n();
const base = `comissao-${useId()}`;
const tComissao = (chave, valores) =>
  t(`${props.prefixo}.ACESSO.COMISSAO.${chave}`, valores);

const escolhida = ref(props.percentual);
const salvando = ref(false);
const salva = ref(null);
const erro = ref('');

const opcoes = computed(() =>
  opcoesDaComissao(
    t,
    {
      rotulo: `${props.prefixo}.ACESSO.COMISSAO.OPCAO`,
      dicaDaMenor: `${props.prefixo}.ACESSO.COMISSAO.MENOR`,
      dicaDaMaior: `${props.prefixo}.ACESSO.COMISSAO.MAIOR`,
    },
    props.faixa
  )
);

// Sem resposta (rede, prazo), a troca pode ter sido gravada ou não: relê o acesso e mostra o que está guardado. Se nem a
// releitura responde, a escolha fica como a pessoa deixou, com o aviso para conferir.
const sincronizar = async () => {
  try {
    const { data } = await ContratadosAPI.acesso(props.agenteId);
    escolhida.value = data.comissao_percentual;
    emit('salva', data);
    erro.value = tComissao('NAO_CONFIRMOU');
  } catch {
    erro.value = tComissao('CONFIRA');
  }
};

const salvar = async () => {
  const anterior = props.percentual;
  salvando.value = true;
  salva.value = null;
  erro.value = '';
  try {
    const { data } = await ContratadosAPI.salvarComissao(
      props.agenteId,
      escolhida.value
    );
    salva.value = data.comissao_percentual;
    emit('salva', data);
  } catch (falha) {
    if (falha?.response) {
      escolhida.value = anterior;
      erro.value = erroDoContratado(t, falha).texto;
    } else {
      await sincronizar();
    }
  } finally {
    salvando.value = false;
  }
};

defineExpose({ salvando });
</script>

<template>
  <div
    data-comissao-salva
    class="flex flex-col gap-2 p-4 rounded-2xl bg-n-solid-2 ring-1 ring-inset ring-n-weak"
  >
    <label :for="`${base}-campo`" class="text-sm font-medium text-n-slate-12">
      {{ tComissao('ROTULO') }}
    </label>
    <ChoiceSelect
      v-model="escolhida"
      variante="campo"
      data-comissao
      :trigger-id="`${base}-campo`"
      :aria-label="tComissao('ROTULO')"
      :options="opcoes"
      :disabled="salvando"
      :invalid="Boolean(erro)"
      :described-by="erro ? `${base}-erro` : `${base}-ajuda`"
      @change="salvar"
    />
    <CampoErro v-if="erro" :id="`${base}-erro`" :texto="erro" />
    <p :id="`${base}-ajuda`" class="m-0 text-sm text-n-slate-11">
      {{ tComissao('AJUDA_DEPOIS') }}
    </p>
    <p
      role="status"
      data-comissao-status
      class="flex items-center gap-1.5 m-0 text-sm text-n-teal-11 empty:hidden"
    >
      <template v-if="salvando">{{ tComissao('SALVANDO') }}</template>
      <template v-else-if="salva !== null">
        <span class="i-lucide-check size-4 shrink-0" aria-hidden="true" />
        {{ tComissao('SALVA', { percentual: salva }) }}
      </template>
    </p>
  </div>
</template>
