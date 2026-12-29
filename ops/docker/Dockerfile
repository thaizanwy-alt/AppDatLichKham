# Chỉ chuyển các thư viện sản xuất đã đối chiếu package-lock. Không kế thừa lớp chứa ứng dụng cũ.
FROM medai13/api:qa62 AS deps
FROM node:24-bookworm-slim
WORKDIR /srv/medai
COPY --from=deps /srv/medai/node_modules ./node_modules
COPY package*.json seed.cjs check.cjs ./
COPY dist ./dist
COPY fonts ./fonts
COPY avatars ./assets/demo-doctors
RUN mkdir /private && chown node:node /private && touch /private/.volume && node -e "require('sharp');require('pg')"
USER node
CMD ["node","dist/src/main.js"]
