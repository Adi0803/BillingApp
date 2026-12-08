# BillingApp

A simple GST billing app for Android. It works fully offline and keeps
everything on the phone: products, customers and bills. It makes PDF
invoices that can be shared on WhatsApp, saved or printed.

This is a demo for one shop owner. Nothing is sent to a server.

## What it does

- **Billing.** Tap **Add item to bill**, type a product code such as
  `bodr5` (or part of the name), pick it, enter the quantity. The bill
  fills most of the screen; tap a line to change or delete it (with
  **Undo**). The bill in progress saves itself.
- **Customers.** The customer pop-up asks for the phone number first and
  suggests up to 3 saved customers as you type. A known number fills in
  the details. Site, PO number and PO date can be added for one bill.
- **Generate bill.** Gives the next invoice number (KB000400, ...) and
  works out CGST + SGST or IGST from the two GSTINs. It also does the
  round-off and the amount in words (lakh/crore). Then it shows the PDF to
  **Share**, **Save** or **Print**. A generated bill is locked; **Edit**
  reopens it and keeps its number.
- **Bills & customers.** All bills with search, and every customer with
  their bills. Start a new bill for a customer from their page.
- **Products.** Code, name, unit ("1 unit = 2 METER"), rate, HSN/SAC and
  GST %. Each bill keeps its own copy, so changing a product never
  changes old bills.
- **Shop details.** Name, address, GSTIN, bank details, invoice prefix and
  number, letterhead image, stamp/signature image and footer.
- **Backup & restore.** One file with everything:
  - **Save** it to the phone, a pendrive or Google Drive, or send it on
    WhatsApp or by email.
  - **Import** adds only what the phone is missing. Products are matched
    by code, customers by phone number, bills by invoice number. Nothing
    already on the phone is changed. New bills are numbered after the
    imported ones, and the import says which number comes next.
  - If no backup has been made for a week, a reminder shows when the app
    opens.

## Installing the APK

1. Open the APK file on the phone.
2. Allow "Install unknown apps" for the app you opened it with, then tap
   **Install**. If Play Protect warns, choose **Install anyway**.
3. To try it out, open **Products** and tap **Load sample data**. This adds
   a demo shop and a few products.

Uninstalling the app deletes its data, so make a backup first. An APK built
on another computer is signed with a different key, so Android asks you to
uninstall the old app before installing it. To keep your data:

1. Back up.
2. Uninstall the old app.
3. Install the new one.
4. Import the backup.

## Building

Needs Flutter 3.50 or later and the Android SDK.

```bash
flutter pub get
flutter test
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. It is
signed with the debug key. Use a permanent signing key before real use, and
keep that key out of git.

`flutter build apk --release -P testBuild=true` builds **BillingApp Test**
instead: the same app under another ID, so it installs next to the real one
and keeps its own data. Use it to try things on a phone that already has real
bills.

`SCREENSHOTS=1 flutter test test/screens_test.dart test/backup_flow_test.dart`
saves a picture of every screen at phone size to `build/screens/`.
`flutter test tool/launcher_icon_test.dart` redraws the launcher icon.

## How it is built

| Folder | What is in it |
|---|---|
| `lib/data` | SQLite tables, the repositories, sample data, backup files |
| `lib/logic` | Money in paise, GST and totals, amount in words, GSTIN checks, product search, the bill being edited |
| `lib/pdf` | The A4 invoice |
| `lib/services` | Stored images, and handing files to other apps (share, save, print, pick) |
| `lib/ui` | The screens |
| `test` | Rules, database, PDF, backup and screen tests |

Money is kept in whole paise and GST rates in basis points, so the totals
are exact. Tax is worked out for each GST rate on the total of its lines.

## Not in this demo

- Automatic daily Google Drive backup (needs Google sign-in and the
  permanent signing key)
- Decimal quantities (feet and inches)
- Paid/unpaid tracking
- Discounts
- Stock
- Marathi/Hindi text on the invoice
- iPhone
