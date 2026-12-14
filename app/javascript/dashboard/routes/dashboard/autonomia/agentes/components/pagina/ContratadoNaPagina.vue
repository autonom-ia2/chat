<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAdmin } from 'dashboard/composables/useAdmin';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import PlanoNaPagina from './PlanoNaPagina.vue';
import { descritorDe } from '../../constants/contratados';

// #3211 (Tarefa 28) — o que só o agente contratado tem na página (mockup aprovado, estados 13, 14 e 16):
// - #3270: a faixa do período grátis (PlanoNaPagina), primeiro: quantos dias faltam, ou que o agente está pausado;
//   #3719: com o "OK, quero continuar" e o "Parar a cobrança";
// - o aviso de que começou a atender, logo depois do último passo (`atendendoNo`: o nome da caixa, ou vazio);
// - o aviso da Universal que recusou o acesso depois (a senha mudou), com "Cadastrar a senha nova";
// - o acesso ao fornecedor: o estado dele, com "Alterar" (ou "Cadastrar"), que abre a gaveta do acesso. #3505: a
//   corretora e o jeito foram para o bloco "Nome e jeito de falar" e o horário da equipe para "Quando passa para a
//   equipe" (PaginaBlocos), como na página dos outros agentes;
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

const emit = defineEmits(['alterarAcesso']);

const { t } = useI18n();
const { isAdmin } = useAdmin();
const mudaAcesso = computed(() => props.podeGerenciar && isAdmin.value);

const dados = computed(() => props.agente.contratado || {});
const prefixo = computed(() => descritorDe(dados.value.modelo)?.prefixo);
const tDoModelo = (chave, ...valores) =>
  t(`${prefixo.value}.${chave}`, ...valores);
const acesso = computed(() => dados.value.acesso || null);
const recusado = computed(() => acesso.value?.estado === 'recusado');
const conferido = computed(() => acesso.value?.estado === 'ok');
// #3505: quem só vê também lê quem resolve, quando o acesso não está conferido (sem isso, o "Recusado" fica sem saída).
// No recusado, quem resolve já está no aviso de cima (GARANTIA_SEM_ACESSO): o cartão não repete.
const soAdmin = computed(
  () =>
    !isAdmin.value &&
    !recusado.value &&
    (props.podeGerenciar || !conferido.value)
);
// Só o login que a Universal aceitou fica guardado (com a dica): sem ele, não há o que alterar, e o botão cadastra.
const cadastrado = computed(() => Boolean(acesso.value?.login_dica));

// O mesmo nome do aviso quando recusado ("Cadastrar a senha nova"); sem login guardado, "Cadastrar".
const rotuloDoAcesso = computed(() => {
  if (recusado.value) return tDoModelo('PAGINA.AVISO_RECUSADO.ACAO');
  return cadastrado.value
    ? t('AGENTS.CONTRATADOS.PAGINA.ALTERAR')
    : t('AGENTS.CONTRATADOS.PAGINA.CADASTRAR');
});

const itensFaz = computed(() => [
  { chave: 'duvidas', texto: tDoModelo('MODELO.FAZ.DUVIDAS') },
  { chave: 'cota', texto: tDoModelo('MODELO.FAZ.COTA') },
  { chave: 'escolhe', texto: tDoModelo('MODELO.FAZ.ESCOLHE') },
  { chave: 'proposta', texto: tDoModelo('MODELO.FAZ.PROPOSTA') },
]);
</script>

<template>
  <PlanoNaPagina
    v-if="dados.plano"
    :agente-id="agente.id"
    :nome="nome"
    :plano="dados.plano"
  />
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
    :garantia="
      mudaAcesso
        ? tDoModelo('PAGINA.AVISO_RECUSADO.GARANTIA')
        : tDoModelo('PAGINA.AVISO_RECUSADO.GARANTIA_SEM_ACESSO')
    "
    :acao="mudaAcesso ? tDoModelo('PAGINA.AVISO_RECUSADO.ACAO') : ''"
    icone-acao="i-lucide-key-round"
    @acao="emit('alterarAcesso')"
  />

  <section
    data-acesso-do-contratado
    aria-labelledby="acesso-do-contratado-titulo"
    class="flex flex-col gap-1 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
  >
    <h2
      id="acesso-do-contratado-titulo"
      class="m-0 text-lg font-semibold text-n-slate-12"
    >
      {{ tDoModelo('PAGINA.ACESSO_TITULO') }}
    </h2>
    <ul class="flex flex-col p-0 m-0 list-none">
      <li
        class="flex flex-col items-start gap-3 py-3 sm:flex-row sm:items-center sm:justify-between"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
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
          class="max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0"
          variante="fantasma"
          :aria-label="
            cadastrado
              ? tDoModelo('PAGINA.ALTERAR_ACESSO_ARIA')
              : tDoModelo('PAGINA.CADASTRAR_ACESSO_ARIA')
          "
          @click="emit('alterarAcesso')"
        >
          {{ rotuloDoAcesso }}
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
