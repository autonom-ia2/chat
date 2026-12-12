<script setup>
import { computed, nextTick, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteErro from './AgenteErro.vue';
import CampoErro from './CampoErro.vue';
import EscolhaRadio from './EscolhaRadio.vue';
import HorarioDaEquipe from './HorarioDaEquipe.vue';
import {
  COMPORTAMENTOS,
  COMPORTAMENTO_PADRAO,
  MAX_NOME,
  MAX_SOBRE,
} from '../constants/contratados';
import { CLASSE_DO_CAMPO, anelDoCampo } from '../utils/campo';
import {
  diasDaEquipe,
  horarioParaOServidor,
  horarioValido,
  resumoDoHorario,
  temDiaAberto,
} from '../utils/horarioDaEquipe';

// #3211 — os dados da corretora no agente contratado (mockup aprovado, estados 03, 04 e 15). Um componente só para
// os dois usos:
// - `contratar` (passo 1 da página do modelo): o nome do agente, o nome e a apresentação da corretora;
// - `editar` (gaveta da página do agente): a `parte` que o "Alterar" abriu. `inicial` traz o que está gravado.
// O botão de enviar fica no rodapé da gaveta de quem usa, que chama `enviar()` (exposto). Os obrigatórios vazios
// bloqueiam o envio aqui mesmo; a recusa do servidor chega por `erro` ({ campo, texto }, utils/contratado): com
// `campo`, o campo fica marcado com o texto embaixo; sem `campo`, ou com um campo que esta tela não mostra (o nome do
// agente no `editar`), o texto vai para o topo do formulário.
// #3505: o contratar leva também o jeito de atender (consultivo ou objetivo, o par da Lia: quando o agente explica o
// seguro; começa no padrão) e o horário da equipe (HorarioDaEquipe; sem nada guardado, seg. a sex., 09:00 às 18:00; o
// servidor confere de novo). No `editar`, cada "Alterar" da página abre uma `parte`: `falar` (o bloco "Nome e jeito de
// falar": o nome do agente, o nome e a apresentação da corretora e o jeito) ou `horario` (do bloco "Quando passa para
// a equipe"). O que a parte não mostra não vai (#3574: sem os nomes, o servidor mantém os guardados sem conferi-los de
// novo): assim o "Salvar" do jeito de falar nunca grava um horário que ninguém escolheu no contratado de antes. #3518: a Lia abre uma parte por linha da página dela, `corretora` (o nome e a apresentação) e `jeito`; o nome
// dela fica na gaveta de foto e nome.
const props = defineProps({
  modo: {
    type: String,
    default: 'contratar',
    validator: v => ['contratar', 'editar'].includes(v),
  },
  inicial: { type: Object, default: () => ({}) },
  // Só no `editar`: o assunto da gaveta.
  parte: {
    type: String,
    default: 'falar',
    validator: v => ['falar', 'horario', 'corretora', 'jeito'].includes(v),
  },
  // O nome do agente, para as ajudas da parte que não mostra o campo do nome (o horário); onde ele aparece, vale o que
  // a pessoa escreve nele.
  nome: { type: String, default: '' },
  ocupado: { type: Boolean, default: false },
  erro: { type: Object, default: null },
  // #3518 — a Lia (cotação) usa o mesmo formulário para nascer: `passo` troca o "Passo 1 de 3" do contratado (vazio
  // esconde) e `acao`, o nome do botão de enviar que o texto do horário recusado manda apertar.
  passo: { type: String, default: null },
  acao: { type: String, default: null },
  // #3704 — a gaveta de criar o Agente de Cotação: só o nome do agente e o da corretora na frente. O jeito de atender,
  // o horário e a apresentação da corretora ficam num cartão "Já vem pronto" com um "Ajustar", que abre os três. Os
  // valores padrão vão do mesmo jeito; uma recusa de um deles (do servidor ou da tela) abre os três.
  enxuto: { type: Boolean, default: false },
});

const emit = defineEmits(['enviar']);

const { t } = useI18n();
const base = `corretora-${useId()}`;
const contratar = computed(() => props.modo === 'contratar');
// Os assuntos de cada parte do `editar`; o contratar mostra todos.
const DA_PARTE = {
  falar: ['nome', 'corretora', 'jeito'],
  horario: ['horario'],
  corretora: ['corretora'],
  jeito: ['jeito'],
};
const mostra = bloco =>
  contratar.value || DA_PARTE[props.parte].includes(bloco);

const nomeAgente = ref(props.inicial.nomeAgente || '');
const nomeCorretora = ref(props.inicial.nomeCorretora || '');
const sobreCorretora = ref(props.inicial.sobreCorretora || '');
const dias = ref(diasDaEquipe(props.inicial.horarioEquipe));
const comportamentoInicial = COMPORTAMENTOS.includes(
  props.inicial.comportamento
)
  ? props.inicial.comportamento
  : COMPORTAMENTO_PADRAO;
const comportamento = ref(comportamentoInicial);
const campoNome = ref(null);
const campoCorretora = ref(null);
const campoSobre = ref(null);
const campoHorario = ref(null);

const CAMPOS = {
  nome_agente: { valor: nomeAgente, elemento: campoNome },
  nome_corretora: { valor: nomeCorretora, elemento: campoCorretora },
  sobre_corretora: { valor: sobreCorretora, elemento: campoSobre },
};
const nomeDaAcao = computed(() => {
  if (props.acao) return props.acao;
  return contratar.value
    ? t('AGENTS.CONTRATADOS.CONTRATAR.ENVIAR')
    : t('AGENTS.CONTRATADOS.CORRETORA.SALVAR');
});
const textoDoPasso = computed(() =>
  props.passo === null ? t('AGENTS.CONTRATADOS.CONTRATAR.PASSO') : props.passo
);
// O horário recusado diz qual dos dois problemas a pessoa tem na tela: nenhum dia marcado, ou um dia com as horas
// trocadas (esse dia também fica marcado no DiaDoHorario). Vale para a recusa do servidor, que tem a mesma regra.
// O texto diz o problema que a tela vê; sem nenhum (a recusa veio só do servidor), o texto geral, sem apontar um dia
// vermelho que não existe.
const erroDoHorarioNaTela = () => {
  if (!temDiaAberto(dias.value))
    return t('AGENTS.CONTRATADOS.HORARIO.ERRO_SEM_DIA');
  if (!horarioValido(dias.value))
    return t('AGENTS.CONTRATADOS.HORARIO.ERRO_HORAS');
  return t('AGENTS.CONTRATADOS.HORARIO.ERRO', { acao: nomeDaAcao.value });
};
const ERRO_LOCAL = {
  nome_agente: () => t('AGENTS.CONTRATADOS.CONTRATAR.NOME.ERRO'),
  nome_corretora: () => t('AGENTS.CONTRATADOS.CONTRATAR.CORRETORA.ERRO'),
  horario_equipe: erroDoHorarioNaTela,
};
const obrigatorios = computed(() => [
  ...(mostra('nome') ? ['nome_agente'] : []),
  ...(mostra('corretora') ? ['nome_corretora'] : []),
]);
// Os campos que esta tela mostra: a recusa de outro campo não pode sumir sem mensagem.
const exibidos = computed(() => [
  ...obrigatorios.value,
  ...(mostra('corretora') ? ['sobre_corretora'] : []),
  ...(mostra('jeito') ? ['comportamento'] : []),
  ...(mostra('horario') ? ['horario_equipe'] : []),
]);
const recusaNaTela = erro =>
  Boolean(erro?.campo) && exibidos.value.includes(erro.campo);

// O nome do agente nas ajudas, o mesmo das outras telas: no contratar, o que a pessoa já escreveu no primeiro campo;
// vazio, as ajudas falam em "o agente".
const nomeDaAjuda = computed(() =>
  mostra('nome') ? nomeAgente.value.trim() : props.nome
);
const sobreAjuda = computed(() =>
  nomeDaAjuda.value
    ? t('AGENTS.CONTRATADOS.CORRETORA.SOBRE_AJUDA', { nome: nomeDaAjuda.value })
    : t('AGENTS.CONTRATADOS.CONTRATAR.SOBRE.AJUDA')
);
const jeitoAjuda = computed(() =>
  nomeDaAjuda.value
    ? t('AGENTS.CONTRATADOS.JEITO.AJUDA_DO_AGENTE', { nome: nomeDaAjuda.value })
    : t('AGENTS.CONTRATADOS.JEITO.AJUDA')
);

const rotulos = computed(() =>
  contratar.value
    ? {
        corretora: t('AGENTS.CONTRATADOS.CONTRATAR.CORRETORA.ROTULO'),
        sobre: t('AGENTS.CONTRATADOS.CONTRATAR.SOBRE.ROTULO'),
        exemplo: t('AGENTS.CONTRATADOS.CONTRATAR.SOBRE.EXEMPLO'),
      }
    : {
        corretora: t('AGENTS.CONTRATADOS.CORRETORA.NOME'),
        sobre: t('AGENTS.CONTRATADOS.CORRETORA.SOBRE'),
        exemplo: t('AGENTS.CONTRATADOS.CONTRATAR.SOBRE.EXEMPLO'),
      }
);

// Os obrigatórios que estavam vazios no último envio; saem quando a pessoa escreve no campo.
const faltando = ref([]);
// A recusa do servidor à vista: sai quando a pessoa mexe no campo que ela marcou.
const doServidor = ref(props.erro);

const opcoesDoJeito = computed(() =>
  COMPORTAMENTOS.map(valor => ({
    valor,
    titulo:
      valor === 'objetivo'
        ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO')
        : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO'),
    texto:
      valor === 'objetivo'
        ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO_TEXTO')
        : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO_TEXTO'),
  }))
);
const campoJeito = ref(null);
const erroNoTopo = ref(null);

// O que já vem pronto no modo enxuto, numa frase por assunto; "Ajustar" abre os três blocos, com o foco no primeiro.
const ajustando = ref(!props.enxuto);
const prontoDoJeito = computed(() => {
  const opcao = opcoesDoJeito.value.find(
    ({ valor }) => valor === comportamento.value
  );
  return t('AGENTS.CONTRATADOS.ENXUTO.PRONTO_JEITO', {
    jeito: opcao.titulo,
    texto: opcao.texto,
  });
});
const prontoDoHorario = computed(() =>
  t('AGENTS.CONTRATADOS.ENXUTO.PRONTO_HORARIO', {
    horario: resumoDoHorario(
      t,
      'AGENTS.CONTRATADOS.HORARIO',
      horarioParaOServidor(dias.value)
    ).join('; '),
  })
);
const ajustar = async () => {
  ajustando.value = true;
  await nextTick();
  campoSobre.value?.focus();
};

const focar = campo => {
  if (campo === 'comportamento') {
    campoJeito.value?.querySelector('[role="radio"][tabindex="0"]')?.focus();
    return;
  }
  if (campo === 'horario_equipe') {
    campoHorario.value?.focar();
    return;
  }
  CAMPOS[campo]?.elemento.value?.focus();
};

watch(
  () => props.erro,
  async erro => {
    doServidor.value = erro;
    if (!erro) return;
    if (
      ['sobre_corretora', 'comportamento', 'horario_equipe'].includes(
        erro.campo
      )
    )
      ajustando.value = true;
    await nextTick();
    // O erro geral (a rede caiu, ou um campo que esta tela não mostra) fica no topo; no celular o botão está lá
    // embaixo, e sem rolar parece que nada aconteceu.
    if (recusaNaTela(erro)) focar(erro.campo);
    else
      erroNoTopo.value?.$el?.scrollIntoView?.({
        block: 'start',
        behavior: 'smooth',
      });
  }
);

const erroDe = campo => {
  if (faltando.value.includes(campo)) return ERRO_LOCAL[campo]();
  if (doServidor.value?.campo !== campo) return '';
  return campo === 'horario_equipe'
    ? erroDoHorarioNaTela()
    : doServidor.value.texto;
};
const erroDoTopo = computed(() =>
  doServidor.value && !recusaNaTela(doServidor.value)
    ? doServidor.value.texto
    : ''
);

const anel = campo => anelDoCampo(Boolean(erroDe(campo)));
const descricao = (campo, ...outros) =>
  [erroDe(campo) ? `${base}-${campo}-erro` : '', ...outros]
    .filter(Boolean)
    .join(' ') || undefined;

const mexeu = campo => {
  faltando.value = faltando.value.filter(item => item !== campo);
  if (doServidor.value?.campo === campo) doServidor.value = null;
};

const mudouHorario = novos => {
  dias.value = novos;
  mexeu('horario_equipe');
};
const erroDoHorario = computed(() => erroDe('horario_equipe'));

const mudouJeito = valor => {
  comportamento.value = valor;
  mexeu('comportamento');
};

const limpos = () => ({
  nomeAgente: nomeAgente.value.trim(),
  nomeCorretora: nomeCorretora.value.trim(),
  sobreCorretora: sobreCorretora.value.trim(),
});

const enviar = () => {
  if (props.ocupado) return;
  const valores = limpos();
  faltando.value = obrigatorios.value.filter(
    campo => !CAMPOS[campo].valor.value.trim()
  );
  if (mostra('horario') && !horarioValido(dias.value)) {
    faltando.value.push('horario_equipe');
  }
  if (faltando.value.length) {
    const [primeiro] = faltando.value;
    if (!ajustando.value && faltando.value.includes('horario_equipe')) {
      ajustando.value = true;
      nextTick(() => focar(primeiro));
    } else focar(primeiro);
    return;
  }
  doServidor.value = null;
  const campos = {};
  if (mostra('nome')) campos.nomeAgente = valores.nomeAgente;
  if (mostra('corretora')) {
    campos.nomeCorretora = valores.nomeCorretora;
    campos.sobreCorretora = valores.sobreCorretora;
  }
  if (mostra('jeito')) campos.comportamento = comportamento.value;
  if (mostra('horario')) {
    campos.horarioEquipe = horarioParaOServidor(dias.value);
  }
  emit('enviar', campos);
};

// Para a gaveta não fechar por Esc ou clique fora com o que a pessoa escreveu ou marcou.
const horarioInicial = JSON.stringify(
  horarioParaOServidor(diasDaEquipe(props.inicial.horarioEquipe))
);
const temMudanca = () => {
  const valores = limpos();
  return (
    Object.keys(valores).some(
      chave => valores[chave] !== (props.inicial[chave] || '').trim()
    ) ||
    JSON.stringify(horarioParaOServidor(dias.value)) !== horarioInicial ||
    comportamento.value !== comportamentoInicial
  );
};

const CAMPO = CLASSE_DO_CAMPO;

defineExpose({ enviar, temMudanca });
</script>

<template>
  <form
    :id="base"
    novalidate
    class="flex flex-col gap-5"
    :aria-busy="ocupado ? 'true' : undefined"
    @submit.prevent="enviar"
  >
    <p
      v-if="contratar && textoDoPasso"
      data-passo
      class="m-0 text-base font-semibold text-n-blue-11"
    >
      {{ textoDoPasso }}
    </p>
    <AgenteErro
      v-if="erroDoTopo"
      ref="erroNoTopo"
      data-erro-do-formulario
      :titulo="erroDoTopo"
    />

    <div v-if="mostra('nome')" class="flex flex-col gap-1">
      <label :for="`${base}-nome`" class="text-sm font-medium text-n-slate-12">
        {{ t('AGENTS.CONTRATADOS.CONTRATAR.NOME.ROTULO') }}
      </label>
      <input
        :id="`${base}-nome`"
        ref="campoNome"
        v-model="nomeAgente"
        data-campo="nome_agente"
        :maxlength="MAX_NOME"
        autocomplete="off"
        :disabled="ocupado"
        :aria-invalid="erroDe('nome_agente') ? 'true' : 'false'"
        :aria-describedby="descricao('nome_agente', `${base}-nome-ajuda`)"
        :class="[CAMPO, anel('nome_agente')]"
        @input="mexeu('nome_agente')"
      />
      <CampoErro
        v-if="erroDe('nome_agente')"
        :id="`${base}-nome_agente-erro`"
        :texto="erroDe('nome_agente')"
      />
      <p :id="`${base}-nome-ajuda`" class="m-0 text-sm text-n-slate-11">
        {{ t('AGENTS.CONTRATADOS.CONTRATAR.NOME.AJUDA') }}
      </p>
    </div>

    <div v-if="mostra('corretora')" class="flex flex-col gap-1">
      <label
        :for="`${base}-corretora`"
        class="text-sm font-medium text-n-slate-12"
      >
        {{ rotulos.corretora }}
      </label>
      <input
        :id="`${base}-corretora`"
        ref="campoCorretora"
        v-model="nomeCorretora"
        data-campo="nome_corretora"
        :maxlength="MAX_NOME"
        autocomplete="off"
        :disabled="ocupado"
        :aria-invalid="erroDe('nome_corretora') ? 'true' : 'false'"
        :aria-describedby="
          descricao('nome_corretora', `${base}-corretora-ajuda`)
        "
        :class="[CAMPO, anel('nome_corretora')]"
        @input="mexeu('nome_corretora')"
      />
      <!-- #3759: o nome vai para a voz ao atender a ligação. -->
      <p :id="`${base}-corretora-ajuda`" class="m-0 text-sm text-n-slate-11">
        {{ t('AGENTS.CONTRATADOS.CONTRATAR.CORRETORA.AJUDA') }}
      </p>
      <CampoErro
        v-if="erroDe('nome_corretora')"
        :id="`${base}-nome_corretora-erro`"
        :texto="erroDe('nome_corretora')"
      />
    </div>

    <section
      v-if="!ajustando"
      data-ja-vem-pronto
      :aria-labelledby="`${base}-pronto`"
      class="flex flex-col gap-3 p-4 rounded-xl bg-n-alpha-1 outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h3
        :id="`${base}-pronto`"
        class="m-0 text-sm font-semibold text-n-slate-12"
      >
        {{ t('AGENTS.CONTRATADOS.ENXUTO.PRONTO_TITULO') }}
      </h3>
      <ul class="flex flex-col gap-2 p-0 m-0 list-none">
        <li class="flex gap-2 text-sm text-n-slate-11">
          <span
            class="i-lucide-check mt-0.5 size-4 shrink-0 text-n-teal-11"
            aria-hidden="true"
          />
          {{ prontoDoJeito }}
        </li>
        <li class="flex gap-2 text-sm text-n-slate-11">
          <span
            class="i-lucide-check mt-0.5 size-4 shrink-0 text-n-teal-11"
            aria-hidden="true"
          />
          {{ prontoDoHorario }}
        </li>
        <li class="flex gap-2 text-sm text-n-slate-11">
          <span
            class="i-lucide-check mt-0.5 size-4 shrink-0 text-n-teal-11"
            aria-hidden="true"
          />
          {{ t('AGENTS.CONTRATADOS.ENXUTO.PRONTO_SOBRE') }}
        </li>
      </ul>
      <button
        type="button"
        data-ajustar
        class="inline-flex items-center justify-center gap-2 px-4 text-sm font-semibold rounded-lg min-h-11 w-full sm:w-fit bg-n-solid-1 text-n-blue-11 outline outline-1 -outline-offset-1 outline-n-blue-8 hover:bg-n-alpha-2 focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="ajustar"
      >
        <span class="i-lucide-sliders-horizontal size-4" aria-hidden="true" />
        {{ t('AGENTS.CONTRATADOS.ENXUTO.AJUSTAR') }}
      </button>
    </section>
    <div v-if="mostra('corretora') && ajustando" class="flex flex-col gap-1">
      <label :for="`${base}-sobre`" class="text-sm font-medium text-n-slate-12">
        {{ rotulos.sobre }}
      </label>
      <textarea
        :id="`${base}-sobre`"
        ref="campoSobre"
        v-model="sobreCorretora"
        data-campo="sobre_corretora"
        rows="4"
        :maxlength="MAX_SOBRE"
        :placeholder="rotulos.exemplo"
        :disabled="ocupado"
        :aria-invalid="erroDe('sobre_corretora') ? 'true' : 'false'"
        :aria-describedby="
          descricao(
            'sobre_corretora',
            `${base}-sobre-ajuda`,
            `${base}-sobre-contador`
          )
        "
        class="py-2 resize-y min-h-32"
        :class="[CAMPO, anel('sobre_corretora')]"
        @input="mexeu('sobre_corretora')"
      />
      <CampoErro
        v-if="erroDe('sobre_corretora')"
        :id="`${base}-sobre_corretora-erro`"
        :texto="erroDe('sobre_corretora')"
      />
      <div
        class="flex flex-col gap-1 sm:flex-row sm:items-start sm:justify-between sm:gap-3"
      >
        <p :id="`${base}-sobre-ajuda`" class="m-0 text-sm text-n-slate-11">
          {{ sobreAjuda }}
        </p>
        <p
          :id="`${base}-sobre-contador`"
          data-contador
          class="self-end m-0 text-sm text-n-slate-11 shrink-0 tabular-nums sm:self-auto"
        >
          {{
            t('AGENTS.CONTRATADOS.CONTRATAR.SOBRE.CONTADOR', {
              atual: sobreCorretora.length,
              maximo: MAX_SOBRE,
            })
          }}
        </p>
      </div>
    </div>

    <div
      v-if="mostra('jeito') && ajustando"
      ref="campoJeito"
      data-jeito-de-atender
      class="relative flex flex-col gap-2"
    >
      <!-- Na gaveta só do jeito, o título dela já diz "Jeito de atender": o rótulo fica para o leitor de tela. -->
      <p
        :id="`${base}-jeito`"
        class="m-0 text-sm font-medium text-n-slate-12"
        :class="{ 'sr-only': !contratar && parte === 'jeito' }"
      >
        {{ t('AGENTS.CONTRATADOS.JEITO.ROTULO') }}
      </p>
      <p :id="`${base}-jeito-ajuda`" class="m-0 text-sm text-n-slate-11">
        {{ jeitoAjuda }}
      </p>
      <CampoErro
        v-if="erroDe('comportamento')"
        :id="`${base}-comportamento-erro`"
        :texto="erroDe('comportamento')"
      />
      <EscolhaRadio
        :model-value="comportamento"
        :rotulo="t('AGENTS.CONTRATADOS.JEITO.ROTULO')"
        :opcoes="opcoesDoJeito"
        @update:model-value="mudouJeito"
      />
    </div>

    <HorarioDaEquipe
      v-if="mostra('horario') && ajustando"
      ref="campoHorario"
      :nome="nomeDaAjuda"
      :rotulo-oculto="!contratar"
      :recolher-no-celular="contratar"
      :model-value="dias"
      :desabilitado="ocupado"
      :erro="erroDoHorario"
      @update:model-value="mudouHorario"
    />
  </form>
</template>
