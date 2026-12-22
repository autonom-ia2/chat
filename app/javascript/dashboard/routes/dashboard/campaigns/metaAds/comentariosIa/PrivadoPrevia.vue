<script setup>
import { computed } from 'vue';
import MensagemFinal from './MensagemFinal.vue';
import { SO_SEGUIDOR, vaiSemMaterial } from './caminhoDoPrivado';
import { nomeDoAutor } from './redes';
import { NOMES } from './quemResponde';

// #3489: a confirmação do "Chamar no privado", numa voz só: quem comentou e o quê, como a mensagem chega (com a cara de uma
// conversa do Instagram), o que aparece no comentário e que depois de mandado não dá para apagar. Tudo vem do Painel
// (`data`) e do comentário (`item`), sem pedir nada ao servidor. No "só para quem me segue", a primeira mensagem é o convite
// com o botão; a mensagem vem depois que a pessoa segue. O Painel não traz foto da Página: sem ela, só o nome da caixa.
// #4039: com `pessoas`, é a de "Mandar para as N pessoas": o número no lugar de quem comentou, e a mesma mensagem. Para quem pediu o
// material, avisa quando a mensagem vai sem arquivo e sem link: ainda dá para mandar, porque o material pode ser o próprio texto.
const props = defineProps({
  // O Painel do servidor.
  data: { type: Object, required: true },
  // O comentário que vai receber o privado; com `pessoas`, o de uma delas (a rede e a caixa são as mesmas).
  item: { type: Object, required: true },
  // Quantas pessoas recebem, no envio para todas.
  pessoas: { type: Number, default: 0 },
  // Esperam o que o post prometeu.
  pediuOMaterial: { type: Boolean, default: false },
});

const KEY = 'META_ADS_COMMENTS_AI.ON.SEND_PRIVATE.DIALOG';
const seguidor = computed(() => props.data.delivery === SO_SEGUIDOR);
const nome = computed(() => nomeDoAutor(props.item));
const mensagem = computed(() =>
  seguidor.value ? props.data.path_texts?.opening : props.data.message
);
const botao = computed(() => {
  if (!seguidor.value) return props.data.button || null;
  const titulo = props.data.path_texts?.opening_button;
  return titulo ? { title: titulo } : null;
});
const arquivo = computed(() =>
  seguidor.value ? null : props.data.file || null
);
const frase = computed(() => props.data.phrases?.[0]);
const noComentario = computed(() => {
  if (props.pessoas) return 'ALL.IN_COMMENT';
  return props.data.writes || props.data.phrases.length > 1
    ? 'IN_COMMENT_MANY'
    : 'IN_COMMENT';
});
const semMaterial = computed(
  () => props.pediuOMaterial && vaiSemMaterial(props.data)
);
// O nome da caixa da rede onde o comentário chegou (a Página que vai mandar).
const caixa = computed(
  () =>
    (props.data.responders || []).find(
      rede => rede.network === props.item.network
    )?.caixa
);
</script>

<template>
  <!-- No celular baixo, só o meio rola: o que falta, o "não dá para apagar" e os botões da janela ficam sempre à vista. -->
  <div
    data-ia-private-preview
    class="flex max-h-[calc(100dvh-17rem)] flex-col gap-4 overflow-y-auto"
  >
    <h3
      data-ia-private-title
      class="m-0 text-base font-medium leading-6 text-n-slate-12"
    >
      {{
        $t(
          `${KEY}.${pessoas ? 'ALL.' : ''}${arquivo ? 'TITLE_FILE' : 'TITLE'}`,
          { material: arquivo?.name, nome, count: pessoas },
          pessoas
        )
      }}
    </h3>
    <p
      v-if="semMaterial"
      data-ia-private-no-material
      class="m-0 flex items-start gap-2 rounded-xl bg-n-amber-2 p-4 text-sm font-medium leading-6 text-n-amber-12 ring-1 ring-inset ring-n-amber-6"
    >
      <span
        class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
        aria-hidden="true"
      />
      {{ $t(`${KEY}.${seguidor ? 'NO_MATERIAL_FOLLOWERS' : 'NO_MATERIAL'}`) }}
    </p>
    <div
      tabindex="0"
      data-ia-private-scroll
      class="flex min-h-32 flex-col gap-4 overflow-y-auto rounded-lg focus:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-n-brand"
    >
      <p
        v-if="!pessoas"
        data-ia-private-commented
        class="m-0 text-sm text-n-slate-11"
      >
        {{ $t(`${KEY}.COMMENTED`, { nome, comentario: item.text }) }}
      </p>
      <div v-if="mensagem" class="flex flex-col gap-2">
        <p class="m-0 text-sm font-medium text-n-slate-12">
          {{ $t(`${KEY}.ARRIVES`) }}
        </p>
        <div
          data-ia-private-frame
          class="flex flex-col gap-2 rounded-2xl bg-n-alpha-1 p-3 ring-1 ring-inset ring-n-weak"
        >
          <div class="flex flex-col">
            <span
              v-if="caixa"
              class="text-sm font-semibold leading-5 text-n-slate-12"
            >
              {{ caixa }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ $t(`${KEY}.CHANNEL`, { rede: NOMES[item.network] }) }}
            </span>
          </div>
          <MensagemFinal
            :message="mensagem"
            :button="botao"
            :file="arquivo"
            direto
            cheio
          />
        </div>
        <p
          v-if="data.writes"
          data-ia-private-may-change
          class="m-0 text-sm text-n-slate-11"
        >
          {{ $t(`${KEY}.${pessoas ? 'ALL.' : ''}MAY_CHANGE`) }}
        </p>
      </div>
      <p
        v-if="frase"
        data-ia-private-phrase
        class="m-0 text-sm leading-5 text-n-slate-12"
      >
        {{ $t(`${KEY}.${noComentario}`, { frase }) }}
      </p>
    </div>
    <p data-ia-private-no-undo class="m-0 text-sm font-medium text-n-slate-12">
      {{ $t(`${KEY}.NO_UNDO`) }}
    </p>
  </div>
</template>
