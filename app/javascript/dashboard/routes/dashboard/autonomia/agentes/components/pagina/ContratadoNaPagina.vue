<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAdmin } from 'dashboard/composables/useAdmin';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import FaixaDoPlano from './FaixaDoPlano.vue';
import { mostraFaixa } from '../../utils/planoDoContratado';
import { descritorDe } from '../../constants/contratados';
import { resumoDoHorario } from '../../utils/horarioDaEquipe';

// #3211 (Tarefa 28) — o que só o agente contratado tem na página (mockup aprovado, estados 13, 14 e 16):
// - #3270: a faixa do período grátis (FaixaDoPlano), primeiro: quantos dias faltam, ou que o agente está pausado;
// - o aviso de que começou a atender, logo depois do último passo (`atendendoNo`: o nome da caixa, ou vazio);
// - o aviso da Universal que recusou o acesso depois (a senha mudou), com "Cadastrar a senha nova";
// - "Corretora e acesso": o nome da corretora, o jeito de atender e o horário da equipe (#3505; o horário "Não
//   informado" no contratado de antes, com "Informar") e o estado do acesso ao portal, cada um com "Alterar", que abre
//   a gaveta só daquele assunto;
// - "O que {nome} faz".
// Quem só vê lê tudo, sem os botões. O acesso ao portal é só do administrador (Tarefa 21): quem gerencia sem ser
// administrador não ganha "Cadastrar a senha nova" nem "Alterar" do acesso (abririam uma gaveta sem saída), e lê
// no lugar que só o administrador cadastra o login e a senha.
// #3273: o que nomeia o fornecedor (o portal, o aviso de recusa, quem cadastra o acesso) e o "O que {nome} faz" vêm do
// prefixo do descritor do modelo (`PAGINA.*` do portal, `ACESSO.SO_ADMIN`, `MODELO.FAZ.*`); o resto do bloco é genérico.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  atendendoNo: { type: String, default: '' },
});

const emit = defineEmits([
  'alterarCorretora',
  'alterarJeito',
  'alterarHorario',
  'alterarAcesso',
]);

const { t } = useI18n();
const { isAdmin } = useAdmin();
const mudaAcesso = computed(() => props.podeGerenciar && isAdmin.value);
const soAdmin = computed(() => props.podeGerenciar && !isAdmin.value);

const dados = computed(() => props.agente.contratado || {});
const prefixo = computed(() => descritorDe(dados.value.modelo)?.prefixo);
const tDoModelo = (chave, ...valores) =>
  t(`${prefixo.value}.${chave}`, ...valores);
const acesso = computed(() => dados.value.acesso || null);
const recusado = computed(() => acesso.value?.estado === 'recusado');
const conferido = computed(() => acesso.value?.estado === 'ok');
// Só o login que a Universal aceitou fica guardado (com a dica): sem ele, não há o que alterar, e o botão cadastra.
const cadastrado = computed(() => Boolean(acesso.value?.login_dica));

const horario = computed(() =>
  resumoDoHorario(t, 'AGENTS.CONTRATADOS.HORARIO', dados.value.horario_equipe)
);
const jeito = computed(() =>
  dados.value.comportamento === 'objetivo'
    ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO')
    : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO')
);
const jeitoTexto = computed(() =>
  dados.value.comportamento === 'objetivo'
    ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO_TEXTO')
    : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO_TEXTO')
);

const itensFaz = computed(() => [
  { chave: 'duvidas', texto: tDoModelo('MODELO.FAZ.DUVIDAS') },
  { chave: 'cota', texto: tDoModelo('MODELO.FAZ.COTA') },
  { chave: 'escolhe', texto: tDoModelo('MODELO.FAZ.ESCOLHE') },
  { chave: 'proposta', texto: tDoModelo('MODELO.FAZ.PROPOSTA') },
]);
</script>

<template>
  <FaixaDoPlano v-if="mostraFaixa(dados.plano)" :plano="dados.plano" />
  <p
    v-if="atendendoNo"
    data-contratado-atendendo
    role="status"
    class="flex items-start gap-3 p-4 m-0 text-base rounded-2xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6 text-n-slate-12"
  >
    <span
      class="i-lucide-circle-check mt-0.5 size-5 shrink-0 text-n-teal-11"
      aria-hidden="true"
    />
    {{ t('AGENTS.CONTRATADOS.PAGINA.ATENDENDO', { nome, canal: atendendoNo }) }}
  </p>
  <AgenteErro
    v-if="recusado"
    data-aviso-recusado
    :titulo="tDoModelo('PAGINA.AVISO_RECUSADO.TITULO', { nome })"
    :garantia="tDoModelo('PAGINA.AVISO_RECUSADO.GARANTIA')"
    :acao="mudaAcesso ? tDoModelo('PAGINA.AVISO_RECUSADO.ACAO') : ''"
    icone-acao="i-lucide-key-round"
    @acao="emit('alterarAcesso')"
  />

  <section
    data-corretora-e-acesso
    aria-labelledby="corretora-e-acesso-titulo"
    class="flex flex-col gap-1 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
  >
    <h2
      id="corretora-e-acesso-titulo"
      class="m-0 text-lg font-semibold text-n-slate-12"
    >
      {{ t('AGENTS.CONTRATADOS.PAGINA.CORRETORA_E_ACESSO') }}
    </h2>
    <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
      <li class="flex items-center justify-between gap-3 py-3">
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t('AGENTS.CONTRATADOS.PAGINA.CORRETORA') }}
          </span>
          <span class="text-base font-medium truncate text-n-slate-12">
            {{ dados.nome_corretora }}
          </span>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-corretora
          variante="contorno"
          :aria-label="t('AGENTS.CONTRATADOS.PAGINA.ALTERAR_CORRETORA_ARIA')"
          @click="emit('alterarCorretora')"
        >
          {{ t('AGENTS.CONTRATADOS.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </li>
      <li
        data-jeito-de-atender
        class="flex items-center justify-between gap-3 py-3"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t('AGENTS.CONTRATADOS.PAGINA.JEITO') }}
          </span>
          <span class="text-base font-medium text-n-slate-12">
            {{ jeito }}
          </span>
          <span class="text-sm text-n-slate-11">{{ jeitoTexto }}</span>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-jeito
          variante="contorno"
          :aria-label="t('AGENTS.CONTRATADOS.PAGINA.ALTERAR_JEITO_ARIA')"
          @click="emit('alterarJeito')"
        >
          {{ t('AGENTS.CONTRATADOS.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </li>
      <li
        data-horario-da-equipe
        class="flex items-center justify-between gap-3 py-3"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO') }}
          </span>
          <template v-if="horario.length">
            <span
              v-for="grupo in horario"
              :key="grupo"
              class="text-base font-medium text-n-slate-12 first-letter:uppercase"
            >
              {{ grupo }}
            </span>
          </template>
          <template v-else>
            <span
              class="flex items-center gap-1.5 text-base font-medium text-n-slate-12"
            >
              <span
                class="i-lucide-circle-dashed size-4 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO_NAO_INFORMADO') }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO_SEM', { nome }) }}
            </span>
          </template>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-horario
          variante="contorno"
          :aria-label="
            horario.length
              ? t('AGENTS.CONTRATADOS.PAGINA.ALTERAR_HORARIO_ARIA')
              : t('AGENTS.CONTRATADOS.PAGINA.INFORMAR_HORARIO_ARIA')
          "
          @click="emit('alterarHorario')"
        >
          {{
            horario.length
              ? t('AGENTS.CONTRATADOS.PAGINA.ALTERAR')
              : t('AGENTS.CONTRATADOS.PAGINA.INFORMAR')
          }}
        </AgenteBotao>
      </li>
      <li class="flex items-center justify-between gap-3 py-3">
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ tDoModelo('PAGINA.PORTAL') }}
          </span>
          <span
            v-if="recusado"
            class="flex items-center gap-1.5 text-base font-medium text-n-ruby-11"
          >
            <span
              class="i-lucide-circle-alert size-4 shrink-0"
              aria-hidden="true"
            />
            {{ t('AGENTS.CONTRATADOS.PAGINA.RECUSADO') }}
          </span>
          <span
            v-else-if="conferido"
            class="flex items-center gap-1.5 text-base font-medium text-n-slate-12"
          >
            <span
              class="i-lucide-circle-check size-4 shrink-0 text-n-teal-11"
              aria-hidden="true"
            />
            {{ t('AGENTS.CONTRATADOS.PAGINA.CONFERIDO') }}
          </span>
          <span
            v-else
            class="flex items-center gap-1.5 text-base font-medium text-n-slate-12"
          >
            <span
              class="i-lucide-circle-dashed size-4 shrink-0 text-n-amber-11"
              aria-hidden="true"
            />
            {{ t('AGENTS.CONTRATADOS.PAGINA.NAO_CONFERIDO') }}
          </span>
          <span
            v-if="soAdmin"
            data-so-admin-pagina
            class="text-sm text-n-slate-11"
          >
            {{ tDoModelo('ACESSO.SO_ADMIN') }}
          </span>
        </span>
        <AgenteBotao
          v-if="mudaAcesso"
          data-alterar-acesso-pagina
          variante="contorno"
          :aria-label="
            cadastrado
              ? tDoModelo('PAGINA.ALTERAR_ACESSO_ARIA')
              : tDoModelo('PAGINA.CADASTRAR_ACESSO_ARIA')
          "
          @click="emit('alterarAcesso')"
        >
          {{
            cadastrado
              ? t('AGENTS.CONTRATADOS.PAGINA.ALTERAR')
              : t('AGENTS.CONTRATADOS.PAGINA.CADASTRAR')
          }}
        </AgenteBotao>
      </li>
    </ul>
  </section>

  <section
    aria-labelledby="contratado-faz-titulo"
    class="flex flex-col gap-3 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
  >
    <h2
      id="contratado-faz-titulo"
      class="m-0 text-lg font-semibold text-n-slate-12"
    >
      {{ t('AGENTS.CONTRATADOS.PAGINA.FAZ_TITULO', { nome }) }}
    </h2>
    <ul data-faz class="flex flex-col gap-3 p-0 m-0 list-none">
      <li
        v-for="item in itensFaz"
        :key="item.chave"
        class="flex items-start gap-3 text-base text-n-slate-12"
      >
        <span
          class="i-lucide-circle-check mt-0.5 size-5 shrink-0 text-n-teal-11"
          aria-hidden="true"
        />
        <span>{{ item.texto }}</span>
      </li>
    </ul>
  </section>
</template>
